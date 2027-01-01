# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/claim_verification/rounds"

# Where a student stands in the Fact Verification exercise's rounds
# (config/claim_verification_rounds.yml): each round's claims and the response
# that finished it, if any; the round they are on now; the claim they have
# taken in it; and whether the whole exercise is done.
#
# Rounds are done in order, so the current round is the first one not yet
# done. A round is done when one of the student's responses in it has
# `completed_at` set; responses keep the round's key, so this doesn't depend
# on which claims the file lists today.
class SummarizeVerificationRounds
  # A round as the student sees it: the round, its claims (VerificationClaim
  # records, in the file's order; see ClaimVerification::Rounds#verification_claims,
  # which creates any this database doesn't have yet), and the response that
  # finished it.
  RoundStatus = Struct.new(:round, :claims, :response, keyword_init: true) do
    def done?
      response.present?
    end
  end

  attr_reader :rounds, :assignment

  def initialize(user:, course:)
    @user = user
    @course = course
    @declared = ClaimVerification::Rounds.new
    @assignment = VerificationClaimAssignment.find_by(user:, course:)
    @rounds = build_rounds
  end

  # The first round not yet done, or nil once all are.
  def current_round
    rounds.find { |status| !status.done? }
  end

  def complete?
    rounds.any? && current_round.nil?
  end

  # The claim the student has taken in the current round, or nil if they have
  # yet to choose one there. A claim taken earlier — in a finished round, or
  # before the exercise had rounds — doesn't count.
  def current_claim
    claim = assignment&.verification_claim
    round = current_round&.round
    claim if round && @declared.round_for(claim) == round
  end

  private

  def build_rounds
    claims = @declared.verification_claims
    finished = finished_responses
    @declared.rounds.map do |round|
      RoundStatus.new(round:, claims: claims.values_at(*round.claims),
                      response: finished[round.key])
    end
  end

  # The response that finished each round, by round key.
  def finished_responses
    VerificationClaimResponse.where(user: @user, course: @course,
                                    round: @declared.rounds.map(&:key))
                             .where.not(completed_at: nil)
                             .includes(:verification_claim)
                             .order(:completed_at).index_by(&:round)
  end
end
