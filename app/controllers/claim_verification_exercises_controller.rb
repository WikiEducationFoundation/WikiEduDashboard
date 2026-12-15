# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/claim_verification/exercise_form"

# Data + entry for the student claim-verification exercise (issue #6910).
# The exercise UI itself is the course SPA: `/courses/*id/verify_claim` falls
# through to `courses#show` and React Router renders the exercise with no
# reloads. This controller serves only that flow's JSON and the slug-less
# entry funnel:
# - GET state: the student's progress through the rounds
#   (config/claim_verification_rounds.yml) — each round's claims, which are
#   done, the current round, the claim taken in it and the response to that
#   claim — plus the form and the end-of-exercise comments.
# - POST take: take one of the current round's claims.
# - POST comments: the end-of-exercise comments box.
# - GET annotated_article: a flagged revision's HTML with its pre-harvested
#   claims tagged. Used by the article picker the rounds replaced, and due to
#   go with it.
# - GET entry (slug-less): infer the course and send the student into its SPA
#   exercise, else show a course picker.
# Verdicts are checked by ClaimVerificationResponsesController.
class ClaimVerificationExercisesController < ApplicationController
  include CourseFromReturnTo
  before_action :require_signed_in

  def state
    @course = course_from_slug
    @summary = SummarizeVerificationRounds.new(user: current_user, course: @course)
    # The response to the claim taken in the current round, if they have
    # checked a verdict on it (responses are keyed per claim).
    @response = @summary.current_claim && VerificationClaimResponse.find_by(
      user: current_user, course: @course, verification_claim: @summary.current_claim
    )
    # The questions to ask: the SPA renders the form from this rather than
    # knowing the exercise itself.
    @form = ClaimVerification::ExerciseForm.new
    # renders state.json.jbuilder
  end

  # JSON: the flagged revision's parsed HTML with its pre-harvested claims tagged,
  # for the in-viewer claim picker. The claim-highlighting hook fetches this once
  # the ArticleViewer shell has resolved the title at the flagged revision.
  def annotated_article
    article = Article.find(params[:article_id])
    annotation = AnnotateRevisionClaims.new(article:, mw_rev_id: params[:mw_rev_id].to_i)
    render json: { html: annotation.html, mw_rev_id: annotation.mw_rev_id }
  end

  # Taking a claim requires course enrollment: any signed-in user may see a
  # course's exercise state, but only a user enrolled in the course may create
  # an assignment record in it. Only a claim of the current round can be taken;
  # the exercise offers no other, so refusing one means a hand-crafted request.
  def take
    @course = course_from_slug
    return head(:forbidden) unless enrolled_in_course?
    round = SummarizeVerificationRounds.new(user: current_user, course: @course).current_round
    claim = round&.claims&.find { |candidate| candidate.id == params[:verification_claim_id].to_i }
    return head(:unprocessable_entity) if claim.nil?
    assign(claim)
    # An earlier response for this same claim, if any (responses are keyed per
    # claim, so switching claims never orphans one) — coming back to a claim
    # brings back the verdicts already checked on it.
    @response = VerificationClaimResponse.find_by(user: current_user, course: @course,
                                                  verification_claim: claim)
    # renders take.json.jbuilder. Claims are shared: no exclusivity is enforced.
  end

  # The end-of-exercise comments box, stored with the student's assignment.
  def comments
    @course = course_from_slug
    return head(:forbidden) unless enrolled_in_course?
    assignment = VerificationClaimAssignment.find_by(user: current_user, course: @course)
    return head(:unprocessable_entity) if assignment.nil?
    assignment.update!(comments: params[:comments].to_s.strip.presence)
    render json: { comments: assignment.comments }
  end

  # Slug-less entry: send the student into the inferred course's SPA exercise,
  # or ask which course when we can't tell.
  def entry
    course = inferred_course
    return render(:course_picker) if course.nil?
    redirect_to "/courses/#{course.slug}/verify_claim"
  end

  private

  # Enrolled in @course via any courses_users role (student, instructor, …).
  def enrolled_in_course?
    current_user.courses.exists?(@course&.id)
  end

  # One active pick per student per course (the assignment's uniqueness), but the
  # same pool claim may be assigned to any number of students.
  def assign(claim)
    @assignment = VerificationClaimAssignment.find_or_initialize_by(user: current_user,
                                                                    course: @course)
    @assignment.update!(verification_claim: claim)
  end

  def course_from_slug
    return if params[:id].blank?
    course = Course.find_by(slug: params[:id])
    raise ActionController::RoutingError, 'Course not found' if course.nil?
    course
  end

  def inferred_course
    @courses = current_user.courses
    course_from_return_to || (@courses.first if @courses.one?)
  end
end
