# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/claim_verification/exercise_form"

module ClaimVerification
  # The rounds of the Fact Verification exercise, as declared in
  # config/claim_verification_rounds.yml: which claims each round offers, the
  # verdict that is correct for them, and the feedback a student gets for each
  # verdict on each claim.
  #
  # The feedback is English-only and lives in that file rather than the locales
  # (see the file's header), so it is returned as written.
  class Rounds
    CONFIG_PATH = "#{Rails.root}/config/claim_verification_rounds.yml"
    UNDETERMINED = 'undetermined'

    # One round: its 1-based position, its internal key (never shown to
    # students), the verdict its claims call for, and its claims' ids in order.
    Round = Data.define(:number, :key, :correct_verdict, :claim_ids)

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
                  claim_ids: config.fetch('claims').map { |claim| claim.fetch('id') })
      end
    end

    # Every claim id offered in any round.
    def claim_ids
      rounds.flat_map(&:claim_ids)
    end

    # The round a claim is offered in, or nil for a claim that isn't part of the
    # exercise (e.g. one taken before the rounds existed).
    def round_for(claim_id)
      rounds.find { |round| round.claim_ids.include?(claim_id) }
    end

    # Whether this verdict is the right one for this claim. "Undetermined" is
    # never right, and a claim outside the rounds has no right answer.
    def correct?(claim_id, verdict)
      round = round_for(claim_id)
      return false if round.nil? || verdict == UNDETERMINED
      verdict == round.correct_verdict
    end

    # What the student is told after giving this verdict on this claim, or nil
    # when there is nothing to say (a claim outside the rounds, or a verdict
    # without feedback).
    def feedback(claim_id, verdict)
      return unless round_for(claim_id)
      return definition['undetermined_feedback'] if verdict == UNDETERMINED
      claim_config(claim_id).dig('feedback', verdict)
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

    def claim_config(claim_id)
      definition['rounds'].flat_map { |round| round['claims'] }
                          .find { |claim| claim['id'] == claim_id }
    end

    def duplicate_claim_errors
      claim_ids.tally.select { |_id, count| count > 1 }
               .map { |id, _count| "claim #{id} is in more than one round" }
    end

    def correct_verdict_errors
      rounds.reject { |round| verdicts.include?(round.correct_verdict) }
            .map { |round| "round #{round.key}: #{round.correct_verdict} is not a verdict" }
    end

    def feedback_errors
      missing = []
      missing << 'undetermined_feedback is missing' if definition['undetermined_feedback'].blank?
      claim_ids.each do |claim_id|
        (verdicts - [UNDETERMINED]).each do |verdict|
          next if feedback(claim_id, verdict).present?
          missing << "claim #{claim_id} has no feedback for #{verdict}"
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
