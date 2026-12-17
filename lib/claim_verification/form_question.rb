# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/claim_verification/answer_gate"

module ClaimVerification
  # One question of the fact-verification exercise form, as declared in
  # config/claim_verification_exercise.yml. Its copy is looked up from the
  # locales by convention from its id (see that file), so a question is fully
  # described by its id, its type, and the answers it accepts.
  #
  # - id: also the key this question's answer is stored under
  # - type: 'choice' (one of `options`), 'text' (free response), or 'prompt' —
  #   not a question at all but a sentence shown among them, with an optional
  #   `action` button; it takes no answer and stores nothing
  # - action: for a prompt, the client-side action its button performs (eg
  #   'choose_different_claim'); the SPA knows which actions exist
  # - options: the answers offered, for a choice question
  # - retired_options: answers no longer offered but still accepted, so a
  #   response recorded with one keeps it and can still be edited
  # - required: submission is blocked until this is answered
  # - visible_when: { other question id => [answers] | true }; asked only when
  #   that earlier answer is one of those, or any answer at all (see AnswerGate)
  # - retired: no longer asked or accepted, but kept so that responses recorded
  #   with an answer to it still show that answer under its question
  FormQuestion = Data.define(:id, :type, :options, :retired_options, :required,
                             :visible_when, :action, :retired) do
    def self.from_config(config)
      new(id: config.fetch('id'), type: config.fetch('type'),
          options: config['options'] || [], retired_options: config['retired_options'] || [],
          required: config['required'] || false, visible_when: config['visible_when'] || {},
          action: config['action'], retired: config['retired'] || false)
    end

    def choice?
      type == 'choice'
    end

    # Whether this item takes an answer at all — a prompt doesn't, so it has no
    # answer key, is never required, and is skipped when answers are recorded.
    def answerable?
      type != 'prompt'
    end

    # Whether this question is asked at all, given the answers so far. A
    # question with no `visible_when` is always asked; a retired one never is.
    def applicable?(answers)
      !retired && AnswerGate.open?(visible_when, answers)
    end

    def label
      I18n.t("claim_verification.form.#{id}_#{label_suffix}")
    end

    # Whether a choice question takes this answer: one it offers, or a retired
    # one still on record.
    def accepts?(answer)
      options.include?(answer) || retired_options.include?(answer)
    end

    # The choice options as value/label pairs, in the order the form offers them.
    def option_labels
      labelled(options)
    end

    # The retired options, labelled the same way, so the summary can still read
    # an answer the form no longer offers.
    def retired_option_labels
      labelled(retired_options)
    end

    private

    def label_suffix
      case type
      when 'choice' then 'question'
      when 'prompt' then 'prompt'
      else 'label'
      end
    end

    # An option may carry a description — a sentence explaining when it's the
    # right answer — shown under its label in the form but not in summaries of
    # a response. Optional per option, so `description` is present only when
    # the copy provides one.
    def labelled(values)
      values.map do |value|
        option = { value:, label: I18n.t("claim_verification.form.#{id}_options.#{value}") }
        description = I18n.t("claim_verification.form.#{id}_option_descriptions.#{value}",
                             default: nil)
        option[:description] = description if description.present?
        option
      end
    end
  end
end
