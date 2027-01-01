# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/claim_verification/exercise_form"

# Records what a student said about finding the source of the claim they have
# taken in the current round of the Fact Verification exercise, as they leave
# it for another claim in the round. A student who couldn't get the source is
# pointed to a different claim, and asked to say what happened; without this,
# those answers would be lost, because answers otherwise reach the server only
# with a verdict check (CheckVerificationClaimVerdict).
#
# The answers are merged into the student's response to the claim, new or
# earlier, keeping only what the exercise asked given them. Leaving doesn't
# finish anything: the response stays open, and once the student has taken
# another claim the instructor views show it as skipped. A response whose round
# is already done is left alone.
class RecordSkippedVerificationClaim
  attr_reader :response, :errors

  def initialize(assignment:, round:, answers:)
    @assignment = assignment
    @round = round
    @answers = answers.to_h.stringify_keys
    @errors = []
    perform
  end

  private

  def perform
    @response = VerificationClaimResponse.find_or_initialize_by(
      user: @assignment.user, course: @assignment.course,
      verification_claim: @assignment.verification_claim
    )
    return @errors << 'this claim is already done' if @response.done?
    # There's only one response per student, course and claim. Only an explicit
    # verdict check can replace a Fall submission, so skip notes can't go there.
    return if @response.persisted? && @response.legacy?

    @response.round = @round.key
    @response.answers = ClaimVerification::ExerciseForm.new
                                                       .applicable_answers(merged_answers)
    @errors.concat(@response.errors.full_messages) unless @response.save
  end

  def merged_answers
    @response.answers.to_h.merge(@answers)
  end
end
