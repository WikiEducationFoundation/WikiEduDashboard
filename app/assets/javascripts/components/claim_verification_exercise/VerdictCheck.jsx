import React, { useEffect, useId, useRef, useState } from 'react';
import PropTypes from 'prop-types';

import { StepHeader, ChoiceQuestion, TextQuestion } from './FormSteps.jsx';
import { isUndetermined } from './rounds';

/*
  The verify step, where the student's verdict is checked as they give it. It
  is declared in config/claim_verification_exercise.yml like any step — its
  heading, instructions, worked example and verdict options come from there —
  but rather than being submitted with the rest of the form, each verdict is
  checked on its own, and the feedback for it (operator copy, per claim, from
  config/claim_verification_rounds.yml) is shown under the question.

  What follows the feedback depends on it:
  - correct: the round is done, and "Next" moves on;
  - wrong: the student may change their verdict and check again, or say why
    they disagree, which also finishes the round;
  - "unable to determine": they may try again, or choose a different claim.

  `response` is the student's response to this claim, if they have checked a
  verdict on it. Its feedback is shown only while the verdict selected is the
  one it was for, so changing the answer clears it until the next check.
  Moving focus to new feedback is what tells a screen reader user it arrived.
  It is a note named by its own text, because a focused element is announced
  by its name and a plain div has none: Orca said only "clickable". A live
  region would instead risk it being read twice, once for the live region and
  once for the focus. spec/features/claim_verification_screen_reader_spec.rb
  checks what Orca says.
*/
export const VerdictCheck = ({
  step, claim, showExamples, answers, onAnswer, response, busy, onCheck, onDisagree,
  onNext, onChooseDifferent
}) => {
  const verdictQuestion = step.questions.find(question => question.id === 'verdict');
  const disagreementQuestion = step.questions.find(question => question.id === 'disagreement');
  const [drafts, setDrafts] = useState({});
  const disagreement = drafts[answers.verdict] || '';
  const setDisagreement = text => setDrafts(prev => ({ ...prev, [answers.verdict]: text }));
  const feedbackRef = useRef(null);
  const feedbackTextId = useId();

  const done = Boolean(response?.completed_at);
  // A skipped claim can have no verdict, and a Fall answer has no checks.
  const checked = answers.verdict && response?.attempts?.length
    && response.answers.verdict === answers.verdict ? response : null;
  const wrong = checked && !checked.correct && !isUndetermined(checked);

  const disagreed = done && checked?.answers.disagreement;
  const feedback = disagreed
    ? `${I18n.t('claim_verification.responses.outcome_disagreed')} · ${I18n.t('training_status.completed')}`
    : checked?.feedback;

  // A new check or a recorded disagreement changes the response; feedback that
  // was already there when the page loaded is not news.
  const responseVersion = response ? `${response.attempts?.length}-${response.completed_at}` : null;
  const seenVersion = useRef(responseVersion);
  useEffect(() => {
    if (responseVersion === seenVersion.current) { return; }
    seenVersion.current = responseVersion;
    feedbackRef.current?.focus();
  }, [responseVersion]);

  const check = (event) => {
    event.preventDefault();
    onCheck();
  };

  const submitDisagreement = (event) => {
    event.preventDefault();
    onDisagree(disagreement);
  };

  return (
    <section className="cv-form__step">
      <StepHeader step={step} showExamples={showExamples} />
      <blockquote className="cv-form__claim">{claim.sentence}</blockquote>
      {claim.source_url && (
        <a className="cv-form__source" href={claim.source_url} target="_blank" rel="noopener noreferrer">
          {I18n.t('claim_verification.source_url')}
        </a>
      )}
      <form onSubmit={check}>
        <ChoiceQuestion
          question={verdictQuestion}
          value={answers.verdict}
          onChange={value => onAnswer('verdict', value)}
          disabled={done || busy}
        />
        {!done && (
          <div className="cv-form__actions">
            <button
              type="submit"
              className="button dark"
              disabled={busy || !answers.verdict || Boolean(checked)}
            >
              {I18n.t('claim_verification.form.check_answer')}
            </button>
          </div>
        )}
      </form>

      {feedback && (
        <div
          ref={feedbackRef}
          tabIndex={-1}
          role="note"
          aria-labelledby={feedbackTextId}
          className={`cv-feedback ${done ? 'cv-feedback--complete' : ''}`}
        >
          <p id={feedbackTextId} className="cv-feedback__text">{feedback}</p>
        </div>
      )}

      {disagreed && (
        <div className="cv-feedback__disagreement">
          <p>{checked.answers.disagreement}</p>
        </div>
      )}

      {wrong && !done && disagreementQuestion && (
        <form className="cv-feedback__disagree" onSubmit={submitDisagreement}>
          <TextQuestion
            question={disagreementQuestion}
            value={disagreement}
            onChange={setDisagreement}
          />
          <div className="cv-form__actions">
            <button type="submit" className="button" disabled={busy || !disagreement.trim()}>
              {I18n.t('claim_verification.form.submit_disagreement')}
            </button>
          </div>
        </form>
      )}

      {isUndetermined(checked) && !done && (
        <div className="cv-form__actions">
          <button type="button" className="button" onClick={onChooseDifferent}>
            {I18n.t('claim_verification.choose_different_claim')}
          </button>
        </div>
      )}

      {done && (
        <div className="cv-form__actions">
          <button type="button" className="button dark" onClick={onNext}>
            {I18n.t('application.next')}
          </button>
        </div>
      )}
    </section>
  );
};

VerdictCheck.propTypes = {
  // The verify step's definition, with its `verdict` and `disagreement` questions.
  step: PropTypes.object.isRequired,
  claim: PropTypes.shape({
    sentence: PropTypes.string.isRequired,
    source_url: PropTypes.string,
  }).isRequired,
  showExamples: PropTypes.bool.isRequired,
  answers: PropTypes.object.isRequired,
  onAnswer: PropTypes.func.isRequired,
  response: PropTypes.shape({
    answers: PropTypes.object.isRequired,
    attempts: PropTypes.array,
    correct: PropTypes.bool,
    feedback: PropTypes.string,
    completed_at: PropTypes.string,
  }),
  busy: PropTypes.bool,
  onCheck: PropTypes.func.isRequired,
  onDisagree: PropTypes.func.isRequired,
  onNext: PropTypes.func.isRequired,
  onChooseDifferent: PropTypes.func.isRequired,
};

export default VerdictCheck;
