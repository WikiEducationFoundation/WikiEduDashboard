# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/claim_verification/exercise_form"
require_dependency "#{Rails.root}/lib/claim_verification/rounds"

# Checks a student's verdict on the claim they have taken in the current round
# of the Fact Verification exercise. It stores their answers (whether they got
# the source, and the verdict), adds the verdict to the response's attempts,
# and — when the verdict is the round's correct one — finishes the round, and
# the exercise with it if this was the last round. What the student is told
# comes from the response afterwards (VerificationClaimResponse#correct?, and
# the feedback in config/claim_verification_rounds.yml).
#
# A wrong verdict leaves the round open: the student can check again, choose a
# different claim in the round, or say why they disagree
# (RecordVerificationDisagreement).
#
# Responses are keyed per claim, so checking again on the same claim — or
# coming back to it after trying another — adds to the same response.
class CheckVerificationClaimVerdict
  attr_reader :response, :exercise_complete

  def initialize(assignment:, round:, answers:)
    @assignment = assignment
    @round = round
    @answers = answers
    @exercise_complete = false
    # A failed training credit must leave the last round open for retry.
    VerificationClaimResponse.transaction { perform }
  end

  private

  def perform
    @response = response_with_answers
    verdict = @response.answer('verdict')
    return @response.errors.add(:answers, 'a verdict is needed to check') if verdict.blank?

    @response.record_attempt(verdict)
    @response.completed_at = Time.zone.now if @response.correct?
    return unless @response.save && @response.done?
    @exercise_complete = CompleteVerificationExercise.new(@assignment).completed
  end

  # The student's response to this claim, new or earlier, with these answers.
  def response_with_answers
    response = VerificationClaimResponse.find_or_initialize_by(
      user: @assignment.user, course: @assignment.course,
      verification_claim: @assignment.verification_claim
    )
    response.round = @round.key
    response.answers = ClaimVerification::ExerciseForm.new.applicable_answers(@answers)
    response
  end
end
