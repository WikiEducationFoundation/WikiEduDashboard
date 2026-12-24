# frozen_string_literal: true

# Records why a student disagrees with the Fact Verification exercise's
# assessment of their verdict, which finishes the round on that verdict — and
# the exercise with it, if this was the last round. Only a wrong verdict can
# be disagreed with: a correct one has already finished the round, and "I was
# unable to determine" is not an assessment to disagree with.
#
# `errors` explains a refusal; the exercise only offers the disagreement box
# after a wrong verdict, so a normal user never sees one.
class RecordVerificationDisagreement
  attr_reader :response, :errors, :exercise_complete

  def initialize(assignment:, disagreement:)
    @assignment = assignment
    @disagreement = disagreement.to_s.strip
    @errors = []
    @exercise_complete = false
    # As with a correct verdict, the round and training credit commit together.
    VerificationClaimResponse.transaction { perform }
  end

  private

  def perform
    @response = VerificationClaimResponse.find_by(
      user: @assignment.user, course: @assignment.course,
      verification_claim: @assignment.verification_claim
    )
    message = refusal
    return @errors << message if message

    @response.answers = @response.answers.merge('disagreement' => @disagreement)
    @response.completed_at = Time.zone.now
    return @errors.concat(@response.errors.full_messages) unless @response.save
    @exercise_complete = CompleteVerificationExercise.new(@assignment).completed
  end

  def refusal
    return 'There is no verdict to disagree with.' if @response.nil? || @response.legacy?
    return 'This claim is already done.' if @response.done?
    return 'Only a wrong verdict can be disagreed with.' unless wrong_verdict?
    'Say why you disagree.' if @disagreement.blank?
  end

  def wrong_verdict?
    verdict = @response.answer('verdict')
    verdict.present? && @response.attempts.last&.fetch('verdict') == verdict &&
      verdict != ClaimVerification::Rounds::UNDETERMINED && !@response.correct?
  end
end
