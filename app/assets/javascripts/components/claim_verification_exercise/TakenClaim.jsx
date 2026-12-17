import React, { useState } from 'react';
import PropTypes from 'prop-types';

import ClaimVerificationAPI from '@components/common/ArticleViewer/claim_verification/ClaimVerificationAPI';
import ClaimAndSource from './ClaimAndSource.jsx';
import FormSteps from './FormSteps.jsx';
import VerdictCheck from './VerdictCheck.jsx';
import { formPropType, visibleQuestions } from './formDefinition';
import { claimsVerified } from './rounds';

/*
  The claim the student has taken in the current round: the claim, its cited
  source, and the rest of the exercise for it — finding the source (the
  form's ordinary steps), then checking a verdict (VerdictCheck). The whole
  exercise happens here in the dashboard.

  Answers are held here and sent with each check; the server keeps only what
  the student's path asked. `response` is their response to this claim so far
  — every check updates it through `onChecked` — and once it is done (the
  round finished) the answers can no longer change and "Next" moves on.
  Choosing a different claim in the round stays possible until then. The
  claim and source values are data.
*/
export const TakenClaim = ({
  headingRef, assignment, form, response, courseSlug, round, totalRounds,
  onChooseDifferent, onChecked, onReload
}) => {
  const claimId = assignment.claim.id;
  const [answers, setAnswers] = useState(response?.answers || {});
  const [busy, setBusy] = useState(false);
  const [failed, setFailed] = useState(false);
  const done = Boolean(response?.completed_at);

  const verifyStep = form.steps.find(step => step.id === 'verify');
  const otherSteps = form.steps.filter(step => step !== verifyStep);

  const answer = (questionId, value) => (
    setAnswers(current => ({ ...current, [questionId]: value }))
  );

  const send = (request) => {
    setBusy(true);
    setFailed(false);
    request.then((result) => {
      setBusy(false);
      onChecked(result);
    }).catch((error) => {
      // Another tab took a different claim. Never retry against that claim.
      if (error.status === 409) { return onReload(); }
      setBusy(false);
      setFailed(true);
    });
  };
  const api = new ClaimVerificationAPI({ courseSlug });

  // A student who couldn't get the source is pointed to another claim and
  // asked what happened. Answers otherwise reach the server only with a
  // verdict check, so leaving saves them first. Leaving goes ahead even if
  // the save fails: the student isn't held on a claim they can't verify.
  const chooseDifferent = () => {
    const couldNotGetSource = answers.source_access && answers.source_access !== 'accessed';
    if (done || !couldNotGetSource) { return onChooseDifferent(); }
    setBusy(true);
    return api.skip(claimId, answers)
      .then(onChooseDifferent, error => (error.status === 409 ? onReload() : onChooseDifferent()))
      .finally(() => setBusy(false));
  };

  return (
    <div className="container narrow claim-verification-exercise">
      {/* The claim counts as verified as soon as its round is done. */}
      <p className="claim-verification-exercise__round">
        {claimsVerified(done ? round : round - 1, totalRounds)}
      </p>
      <div className="claim-verification-exercise__intro claim-verification-exercise__taken-header">
        <h1 ref={headingRef} tabIndex={-1}>{I18n.t('claim_verification.your_selected_claim')}</h1>
        {/*
          Switching claims sits up here with the heading, not below the form:
          a student decides their claim isn't the one they want while reading
          it, and down at the foot of the form it was easy to miss entirely.
        */}
        {!done && (
          <button type="button" className="button" onClick={chooseDifferent} disabled={busy}>
            {I18n.t('claim_verification.choose_different_claim')}
          </button>
        )}
      </div>

      <ClaimAndSource claim={assignment.claim} />

      <div className="cv-form">
        <fieldset className="cv-form__locked" disabled={done || busy}>
          <FormSteps
            steps={otherSteps}
            answers={answers}
            onAnswer={answer}
            handlers={{ onChooseDifferent: chooseDifferent }}
          />
        </fieldset>
        {verifyStep && visibleQuestions(verifyStep, answers).length > 0 && (
          <VerdictCheck
            step={verifyStep}
            claim={assignment.claim}
            showExamples={round === 1}
            answers={answers}
            onAnswer={answer}
            response={response}
            busy={busy}
            onCheck={() => send(api.check(claimId, answers))}
            onDisagree={text => send(api.disagree(claimId, text))}
            onNext={onReload}
            onChooseDifferent={chooseDifferent}
          />
        )}
        {failed && (
          <p className="cv-form__error" role="alert">
            {I18n.t('claim_verification.form.submit_failed')}
          </p>
        )}
      </div>
    </div>
  );
};

TakenClaim.propTypes = {
  headingRef: PropTypes.object.isRequired,
  assignment: PropTypes.shape({
    claim: PropTypes.object.isRequired,
  }).isRequired,
  // The questions the exercise asks, as sent by the server.
  form: formPropType.isRequired,
  // The response to this claim so far, if a verdict has been checked on it.
  response: PropTypes.object,
  courseSlug: PropTypes.string.isRequired,
  // The current round's number, and how many there are.
  round: PropTypes.number.isRequired,
  totalRounds: PropTypes.number.isRequired,
  onChooseDifferent: PropTypes.func.isRequired,
  // Called with { response, exercise_complete } after each check or disagreement.
  onChecked: PropTypes.func.isRequired,
  // Refresh after finishing a round or when another tab changed claims.
  onReload: PropTypes.func.isRequired,
};

export default TakenClaim;
