# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/claim_verification/answer_gate"

module ClaimVerification
  # One step of the fact-verification exercise form: a heading, optional
  # instructions, and the questions asked under it. Declared in
  # config/claim_verification_exercise.yml, which also documents how the copy is
  # looked up from the step's id.
  #
  # `number` is assigned by ExerciseForm rather than written into the copy, so
  # reordering the steps renumbers them; an unnumbered step (`heading: false`)
  # has no number and no heading, like the closing comments field.
  #
  # `illustration` names a client-side component shown between the step's
  # instructions and its questions (the verify step's worked example); nil for
  # steps that have none. The name is passed through as declared — the SPA
  # knows which components exist.
  #
  # A `retired` step is no longer asked, but its questions are kept so that
  # responses recorded while it was asked still read correctly. It has no
  # number, so the steps still asked number on without a gap.
  FormStep = Data.define(:id, :number, :questions, :visible_when, :illustration,
                         :retired) do
    def self.from_config(config, number:)
      new(id: config.fetch('id'), number:,
          questions: (config['questions'] || []).map { |q| FormQuestion.from_config(q) },
          visible_when: config['visible_when'] || {},
          illustration: config['illustration'], retired: config['retired'] || false)
    end

    def numbered?
      !number.nil?
    end

    # Whether the step is shown at all, given the answers so far. A retired
    # step never is.
    def applicable?(answers)
      !retired && AnswerGate.open?(visible_when, answers)
    end

    # "Step 4: Find the source" — the number is composed in, not part of the copy.
    # The format string is shared with the two steps that come before the form
    # (see app/assets/javascripts/components/claim_verification_exercise/steps.js),
    # so every step of the exercise reads as one sequence.
    def heading
      return unless numbered?
      I18n.t('claim_verification.step_heading',
             number:, name: I18n.t("claim_verification.form.step_#{id}"))
    end

    # Steps may explain themselves before asking; most do, the comments step
    # doesn't. `default: nil` rather than I18n.exists?, so a locale missing this
    # string still falls back to English instead of dropping the instructions.
    def instructions
      I18n.t("claim_verification.form.#{id}_instructions", default: nil).presence
    end
  end
end
