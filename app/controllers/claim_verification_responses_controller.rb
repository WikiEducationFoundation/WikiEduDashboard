# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/claim_verification/exercise_form"

# Student responses for the claim-verification exercise, which is done
# entirely in the dashboard. A student checks a verdict on the claim they have
# taken in the current round (`check`), and may say why they disagree with the
# feedback on a wrong one (`disagree`), and leaves a claim with what they found
# about its source (`skip`); `index` serves the responses back —
# everyone's for the course's instructional staff, their own for an enrolled
# student.
class ClaimVerificationResponsesController < ApplicationController
  respond_to :json
  before_action :require_signed_in
  before_action :set_course
  before_action :require_claim_in_current_round, only: %i[check disagree skip]

  # Records the student's answers and checks their verdict; the response
  # carries whether it was correct and the feedback for it.
  def check
    result = CheckVerificationClaimVerdict.new(assignment: @assignment, round: @round,
                                               answers: check_params)
    return render_errors(result.response.errors.full_messages) if result.response.errors.any?
    render_result(result)
  end

  # Records why the student disagrees with the feedback on their wrong verdict,
  # which finishes the round.
  def disagree
    result = RecordVerificationDisagreement.new(assignment: @assignment,
                                                disagreement: params[:disagreement])
    return render_errors(result.errors) if result.errors.any?
    render_result(result)
  end

  # Records the student's answers about finding the source as they leave the
  # claim for another; see RecordSkippedVerificationClaim.
  def skip
    result = RecordSkippedVerificationClaim.new(assignment: @assignment, round: @round,
                                                answers: skip_params)
    return render_errors(result.errors) if result.errors.any?
    head :no_content
  end

  # Submitted responses plus taken-but-unsubmitted claims, scoped to the
  # viewer: the course's instructional staff read everyone's, while an
  # enrolled student reads only their own.
  def index
    scope = viewer_scope
    return head(:forbidden) if scope.nil?
    @responses = VerificationClaimResponse.where(course: @course, **scope)
                                          .includes(:user, verification_claim: :wiki)
                                          .order(:created_at)
    @assignments = VerificationClaimAssignment.where(course: @course, **scope)
                                              .includes(:user, verification_claim: :wiki)
    @pending = pending_assignments
    # The questions each response answered, so the view can show them as asked.
    @form = ClaimVerification::ExerciseForm.new
    # renders index.json.jbuilder
  end

  private

  # The answers a check records: everything the exercise asks except the
  # disagreement, which only `disagree` records.
  def check_params
    params.permit(*(ClaimVerification::ExerciseForm.new.answer_keys - ['disagreement']))
  end

  # What leaving a claim records: the answers of the find-the-source step.
  def skip_params
    form = ClaimVerification::ExerciseForm.new
    find_source = form.steps.find { |step| step.id == 'find_source' }
    params.permit(*(find_source.questions.map(&:id) & form.answer_keys))
  end

  # The assignment can change in another tab. Only accept answers for the
  # claim the student actually saw, and let a stale tab refresh on conflict.
  def require_claim_in_current_round
    return head(:forbidden) unless enrolled_in_course?
    summary = SummarizeVerificationRounds.new(user: current_user, course: @course)
    return head(:unprocessable_entity) if summary.current_claim.nil?
    return head(:conflict) if params[:verification_claim_id].to_s != summary.current_claim.id.to_s
    @assignment = summary.assignment
    @round = summary.current_round.round
  end

  def render_result(result)
    @response = result.response
    @exercise_complete = result.exercise_complete
    render :result
  end

  def render_errors(messages)
    render json: { errors: messages }, status: :unprocessable_entity
  end

  # Who may read what: staff read everyone's responses ({}), an enrolled
  # student reads only their own, and anyone else is refused (nil).
  def viewer_scope
    return {} if can_view_responses?
    return { user: current_user } if enrolled_in_course?
    nil
  end

  # Current claims with no response yet. Responses are keyed per claim, so a
  # student who answered for an earlier claim and then took a new one counts
  # as pending again for the new claim.
  def pending_assignments
    responded = @responses.map { |r| [r.user_id, r.verification_claim_id] }.to_set
    @assignments.reject do |assignment|
      responded.include?([assignment.user_id, assignment.verification_claim_id])
    end
  end

  def enrolled_in_course?
    current_user.courses.exists?(@course.id)
  end

  # Any non-student course role (or admin) may read the responses; students
  # may not see each other's answers.
  NONSTUDENT_ROLES = [
    CoursesUsers::Roles::INSTRUCTOR_ROLE,
    CoursesUsers::Roles::CAMPUS_VOLUNTEER_ROLE,
    CoursesUsers::Roles::ONLINE_VOLUNTEER_ROLE,
    CoursesUsers::Roles::WIKI_ED_STAFF_ROLE
  ].freeze

  def can_view_responses?
    current_user.admin? ||
      current_user.courses_users.exists?(course: @course, role: NONSTUDENT_ROLES)
  end

  def set_course
    @course = Course.find_by(slug: params[:id])
    raise ActionController::RoutingError, 'Course not found' if @course.nil?
  end
end
