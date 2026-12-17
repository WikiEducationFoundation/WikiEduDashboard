# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/claim_verification/rounds"

# The exercise's rounds (config/claim_verification_rounds.yml) would create
# their nine claims in any database that lacks them, so specs run with no
# rounds, and declare their own with `verification_rounds` when they mean to
# exercise them.
module ClaimVerificationRoundsHelper
  VERDICTS = %w[full_support partial_support unsupported contradicted].freeze
  CORRECT = { 'supported' => 'full_support', 'partial' => 'partial_support',
              'unsupported' => 'unsupported' }.freeze

  # Declare up to three rounds, in the real file's order, from lists of
  # VerificationClaims: `verification_rounds([a, b], [c], [d])`. Each claim is
  # declared by its own fields, as the real file does, so it matches its record.
  # Its feedback for a verdict reads "Feedback on <claim id> for <verdict>".
  def verification_rounds(*claim_lists)
    rounds = CORRECT.keys.zip(claim_lists).filter_map do |key, claims|
      next if claims.nil?
      { 'key' => key, 'correct_verdict' => CORRECT[key],
        'claims' => claims.map { |claim| declared_claim(claim) } }
    end
    allow(ClaimVerification::Rounds).to receive(:definition)
      .and_return('wiki' => { 'language' => 'en', 'project' => 'wikipedia' },
                  'undetermined_feedback' => 'Try another claim.', 'rounds' => rounds)
  end

  # Read config/claim_verification_rounds.yml for real.
  def real_verification_rounds
    allow(ClaimVerification::Rounds).to receive(:definition).and_call_original
  end

  private

  def declared_claim(claim)
    claim.attributes.slice('article_title', 'mw_rev_id', 'ref_id', 'sentence', 'context',
                           'cite_text', 'source_url', 'archive_url')
         .merge('feedback' => feedback(claim))
  end

  def feedback(claim)
    VERDICTS.index_with { |verdict| "Feedback on #{claim.id} for #{verdict}" }
  end
end

RSpec.configure do |config|
  config.include ClaimVerificationRoundsHelper
  config.before { verification_rounds }
end
