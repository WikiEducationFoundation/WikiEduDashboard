# frozen_string_literal: true

# The exercise form's definition with its copy resolved for the current locale:
# the steps, their questions, and the answers each offers. The SPA renders both
# the form and the submitted-answers summary from this, so adding a question or
# reordering the steps in config/claim_verification_exercise.yml needs no
# JavaScript change. `form` is a ClaimVerification::ExerciseForm.
#
# `visible_when` is passed through as declared — the client applies it live as
# the student answers, and the server applies it again on submission.
# `retired_options` are answers no longer offered, sent labelled so a response
# recorded with one still reads correctly. `illustration` names the client-side
# component a step shows between its instructions and questions, if any.
# `retired` steps and questions are no longer asked: they are sent so that a
# response recorded while they were asked still shows those answers.
json.steps form.steps do |step|
  json.id step.id
  json.heading step.heading
  json.instructions step.instructions
  json.illustration step.illustration
  json.visible_when step.visible_when
  json.retired step.retired

  json.questions step.questions do |question|
    json.call(question, :id, :type, :required, :visible_when, :retired)
    json.label question.label
    json.action question.action if question.action
    if question.choice?
      json.options question.option_labels
      json.retired_options question.retired_option_labels
    end
  end
end
