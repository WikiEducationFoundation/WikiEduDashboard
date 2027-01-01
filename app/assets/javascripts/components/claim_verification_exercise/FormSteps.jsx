import React from 'react';
import PropTypes from 'prop-types';

import markdownIt from '~/app/assets/javascripts/utils/markdown_it';
import { visibleQuestions, retiredOptions } from './formDefinition';
import VerificationExample from './VerificationExample.jsx';

/*
  The pieces the exercise's form is built from, rendered from the definition
  the server sends from config/claim_verification_exercise.yml: steps with
  their headings, instructions and illustrations, and the questions under
  them. They know nothing of the exercise itself, so refining it is a change
  to that file and its copy, not to this one.

  FormSteps renders whole steps of questions as the student answers them. The
  verify step is the exception: its verdict is checked as it is given, so
  VerdictCheck renders it from the same pieces (StepHeader, ChoiceQuestion,
  TextQuestion).
*/

// The components a step may name as its `illustration` in
// config/claim_verification_exercise.yml, shown between the step's
// instructions and its questions. A worked example needs layout and images
// that Markdown copy can't carry, so it is a component; the config still
// decides which step shows it.
const ILLUSTRATIONS = {
  verification_example: VerificationExample,
};

// Step instructions are operator copy that may link out (eg to the Reliable
// Sources policy), so they render as Markdown with bare URLs linkified and
// opening in a new tab — the exercise itself stays in the tab behind.
const md = markdownIt({ openLinksExternally: true });

export const StepInstructions = ({ instructions }) => (
  <div
    className="cv-form__step-instructions"
    dangerouslySetInnerHTML={{ __html: md.render(instructions) }}
  />
);

StepInstructions.propTypes = {
  instructions: PropTypes.string.isRequired,
};

// The options to show: those offered, plus — checked but disabled — a retired
// one when it is the student's recorded answer, so a response saved before an
// option was dropped still reads correctly while being edited. Picking an
// offered option replaces it; it can't be chosen again.
const shownOptions = (question, value) => [
  ...question.options,
  ...retiredOptions(question)
    .filter(option => option.value === value)
    .map(option => ({ ...option, retired: true })),
];

// One multiple-choice question as a fieldset of radios. Both the question and
// its options are operator copy resolved server-side, so this knows none of it.
// An option may come with a description (when its answer applies), shown under
// the label; it sits inside the <label> so it is part of the option's name and
// of its click target. `disabled` holds the answer once it can no longer change.
export const ChoiceQuestion = ({ question, value, onChange, disabled }) => (
  <fieldset className="cv-form__question" disabled={disabled}>
    <legend className="cv-form__question-label">{question.label}</legend>
    {shownOptions(question, value).map(option => (
      <label key={option.value} className="cv-form__option">
        <input
          type="radio"
          name={question.id}
          value={option.value}
          checked={value === option.value}
          disabled={option.retired}
          onChange={() => onChange(option.value)}
        />
        <span className="cv-form__option-text">
          <span>{option.label}</span>
          {option.description && (
            <span className="cv-form__option-description">{option.description}</span>
          )}
        </span>
      </label>
    ))}
  </fieldset>
);

ChoiceQuestion.propTypes = {
  question: PropTypes.object.isRequired,
  value: PropTypes.string,
  onChange: PropTypes.func.isRequired,
  disabled: PropTypes.bool,
};

export const TextQuestion = ({ question, value, onChange }) => (
  <div className="cv-form__question">
    <label className="cv-form__question-label" htmlFor={`cv-form-${question.id}`}>
      {question.label}
    </label>
    <textarea
      id={`cv-form-${question.id}`}
      className="cv-form__textarea"
      rows={3}
      value={value || ''}
      onChange={event => onChange(event.target.value)}
    />
  </div>
);

TextQuestion.propTypes = {
  question: PropTypes.object.isRequired,
  value: PropTypes.string,
  onChange: PropTypes.func.isRequired,
};

// A prompt: a sentence in the flow of questions (gated like one) with, when the
// config names an `action`, a button that performs it. The actions a prompt
// may name, each with the handler prop it calls and the label of its button.
const ACTIONS = {
  choose_different_claim: {
    handlerProp: 'onChooseDifferent',
    label: () => I18n.t('claim_verification.choose_different_claim'),
  },
};

const PromptItem = ({ question, handlers }) => {
  const action = ACTIONS[question.action];
  const onAction = action && handlers[action.handlerProp];
  return (
    <div className="cv-form__prompt">
      <p className="cv-form__prompt-text">{question.label}</p>
      {onAction && (
        <button type="button" className="button" onClick={onAction}>
          {action.label()}
        </button>
      )}
    </div>
  );
};

PromptItem.propTypes = {
  question: PropTypes.object.isRequired,
  handlers: PropTypes.object.isRequired,
};

const renderItem = (question, answers, answer, handlers) => {
  if (question.type === 'prompt') {
    return <PromptItem key={question.id} question={question} handlers={handlers} />;
  }
  const Component = question.type === 'choice' ? ChoiceQuestion : TextQuestion;
  return (
    <Component
      key={question.id}
      question={question}
      value={answers[question.id]}
      onChange={value => answer(question.id, value)}
    />
  );
};

// A step's heading, instructions and illustration, as declared.
export const StepHeader = ({ step, showExamples = true }) => (
  <>
    {step.heading && <h2 className="cv-form__step-heading">{step.heading}</h2>}
    {step.instructions && <StepInstructions instructions={step.instructions} />}
    {ILLUSTRATIONS[step.illustration] && React.createElement(
      ILLUSTRATIONS[step.illustration], { expanded: showExamples }
    )}
  </>
);

StepHeader.propTypes = {
  step: PropTypes.object.isRequired,
  showExamples: PropTypes.bool,
};

/*
  Steps of the form, each shown once its gate opens (`visible_when`), with the
  questions currently asked under it. Answers are held by the caller in one
  hash keyed by question id (`answers`, changed through `onAnswer`); the
  server drops whatever the student's path didn't ask, so answers left behind
  by a changed choice are harmless. `handlers` are what prompts' action
  buttons call (see ACTIONS).
*/
export const FormSteps = ({ steps, answers, onAnswer, handlers = {} }) => (
  steps.map(step => (
    visibleQuestions(step, answers).length > 0 && (
      <section className="cv-form__step" key={step.id}>
        <StepHeader step={step} />
        {visibleQuestions(step, answers).map(question => (
          renderItem(question, answers, onAnswer, handlers)
        ))}
      </section>
    )
  ))
);

FormSteps.propTypes = {
  steps: PropTypes.arrayOf(PropTypes.object).isRequired,
  answers: PropTypes.object.isRequired,
  onAnswer: PropTypes.func.isRequired,
  handlers: PropTypes.object,
};

export default FormSteps;
