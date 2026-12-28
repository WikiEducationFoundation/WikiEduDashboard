# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/claim_verification/exercise_form"
require_dependency "#{Rails.root}/lib/claim_verification/declared_claim"

module ClaimVerification
  # The rounds of the Fact Verification exercise, as declared in
  # config/claim_verification_rounds.yml: which claims each round offers, the
  # verdict that is correct for them, and the feedback a student gets for each
  # verdict on each claim.
  #
  # The file writes each claim out in full (DeclaredClaim) rather than naming
  # a database id, so it means the same in every environment. A claim is
  # matched to its VerificationClaim by wiki, revision and sentence, and
  # `verification_claims` creates any the database doesn't have yet.
  #
  # The feedback is English-only and lives in that file rather than the locales
  # (see the file's header), so it is returned as written.
  class Rounds
    CONFIG_PATH = "#{Rails.root}/config/claim_verification_rounds.yml"
    UNDETERMINED = 'undetermined'

    # One round: its 1-based position, its internal key (never shown to
    # students), the verdict its claims call for, and its claims in order.
    Round = Data.define(:number, :key, :correct_verdict, :claims)

    # The round with this key, or nil (e.g. a key since removed from the file).
    def round_keyed(key)
      rounds.find { |round| round.key == key }
    end

    def self.definition
      # Reloaded every time outside production so editing the rounds doesn't
      # need a restart, matching ExerciseForm and RolloutList.
      return load_definition unless Rails.env.production?
      @definition ||= load_definition
    end

    def self.load_definition
      return { 'rounds' => [] } unless File.exist?(CONFIG_PATH)
      YAML.load_file(CONFIG_PATH)
    end

    def rounds
      @rounds ||= definition['rounds'].each_with_index.map do |config, index|
        Round.new(number: index + 1, key: config.fetch('key'),
                  correct_verdict: config.fetch('correct_verdict'),
                  claims: config.fetch('claims').map { |claim| DeclaredClaim.from_config(claim) })
      end
    end

    # The VerificationClaim for each declared claim, by DeclaredClaim. One the
    # database doesn't have yet is created from the file. If a claim matches
    # more than one record, the one with the declared footnote id is used, or
    # else the oldest, so the choice is stable.
    def verification_claims
      @verification_claims ||= find_or_create_verification_claims
    end

    # Show any wording corrections and the source the feedback was written
    # for, keeping the harvested record for matching and tracking work.
    def claim_for_display(claim)
      declared = declared_claim_for(claim)
      return claim unless declared
      VerificationClaim.new(declared.display_attributes.merge(wiki: claim.wiki))
    end

    # The round a VerificationClaim is offered in, or nil for a claim that
    # isn't part of the exercise (e.g. one taken before the rounds existed).
    def round_for(claim)
      declared = declared_claim_for(claim)
      declared && rounds.find { |round| round.claims.include?(declared) }
    end

    # Whether this verdict is the right one for this VerificationClaim.
    # "Undetermined" is never right, and a claim outside the rounds has no
    # right answer.
    def correct?(claim, verdict)
      round = round_for(claim)
      return false if round.nil? || verdict == UNDETERMINED
      verdict == round.correct_verdict
    end

    # What the student is told after giving this verdict on this
    # VerificationClaim, or nil when there is nothing to say (a claim outside
    # the rounds, or a verdict without feedback).
    def feedback(claim, verdict)
      declared = declared_claim_for(claim)
      return if declared.nil?
      feedback_on(declared, verdict)
    end

    # What is wrong with the declaration, as developer-facing messages: a claim
    # in more than one round, a correct verdict the form doesn't offer, or a
    # claim missing feedback for a verdict the form offers. Checked against the
    # real file by spec/lib/claim_verification/rounds_spec.rb.
    def errors
      duplicate_claim_errors + correct_verdict_errors + feedback_errors
    end

    private

    # Read once per instance, so one request sees one version of the file.
    def definition
      @definition ||= self.class.definition
    end

    def declared_claims
      rounds.flat_map(&:claims)
    end

    # The wiki every claim in the file is on, as Wiki attributes.
    def wiki_attributes
      definition.fetch('wiki').slice('language', 'project').symbolize_keys
    end

    def declared_claim_for(claim)
      return if claim.nil? || declared_claims.empty? || !on_rounds_wiki?(claim)
      declared_claims.find { |declared| declared.matches?(claim) }
    end

    def on_rounds_wiki?(claim)
      wiki_attributes.all? { |attribute, value| claim.wiki&.public_send(attribute) == value }
    end

    def feedback_on(declared, verdict)
      return definition['undetermined_feedback'] if verdict == UNDETERMINED
      declared.feedback[verdict]
    end

    def find_or_create_verification_claims
      return {} if declared_claims.empty?
      wiki = Wiki.get_or_create(**wiki_attributes)
      existing = VerificationClaim.where(wiki:, mw_rev_id: declared_claims.map(&:mw_rev_id).uniq)
                                  .order(:id).to_a
      declared_claims.to_h do |declared|
        [declared, existing_record(declared, existing) ||
                   VerificationClaim.create!(declared.attributes.merge(wiki:))]
      end
    end

    def existing_record(declared, existing)
      candidates = existing.select { |candidate| declared.matches?(candidate) }
      candidates.find { |candidate| declared.exact?(candidate) } || candidates.first
    end

    def duplicate_claim_errors
      declared_claims.group_by(&:identity).values.select { |same| same.length > 1 }
                     .map { |same| "#{same.first.label} is in more than one round" }
    end

    def correct_verdict_errors
      rounds.reject { |round| verdicts.include?(round.correct_verdict) }
            .map { |round| "round #{round.key}: #{round.correct_verdict} is not a verdict" }
    end

    def feedback_errors
      missing = []
      missing << 'undetermined_feedback is missing' if definition['undetermined_feedback'].blank?
      declared_claims.each do |declared|
        (verdicts - [UNDETERMINED]).each do |verdict|
          next if feedback_on(declared, verdict).present?
          missing << "#{declared.label} has no feedback for #{verdict}"
        end
      end
      missing
    end

    # The verdicts the exercise form offers students.
    def verdicts
      @verdicts ||= ExerciseForm.new.questions.find { |question| question.id == 'verdict' }
                                &.options || []
    end
  end
end
