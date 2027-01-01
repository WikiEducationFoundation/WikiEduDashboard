import React from 'react';
import PropTypes from 'prop-types';

import { answerLabel, formPropType } from './formDefinition';
import { roundProgress } from './rounds';

// How a response's round stands: done on a correct verdict, done because the
// student disagreed with the feedback on a wrong one, left for another claim,
// or still going.
const outcomeLabel = (response) => {
  if (response.skipped) { return I18n.t('claim_verification.responses.outcome_skipped'); }
  if (!response.completed_at) { return I18n.t('claim_verification.responses.pending_heading'); }
  if (response.correct) { return I18n.t('claim_verification.responses.outcome_correct'); }
  return I18n.t('claim_verification.responses.outcome_disagreed');
};

/*
  For an instructor reading a student's response in the rounds: which round
  it is, how the round stands, and every verdict the student checked on the
  claim, in order — the answers below show only the last. Responses from
  before the exercise had rounds (`legacy`) have none of this, so nothing
  shows for them.
*/
export const RoundOutcome = ({ form, response, roundCount }) => {
  if (response.legacy || !response.round_number) { return null; }
  const attempts = (response.attempts || [])
    .map(attempt => answerLabel(form, 'verdict', attempt.verdict));

  return (
    <div className="cv-round-outcome">
      <p className="cv-round-outcome__round">
        {roundProgress(response.round_number, roundCount)}
        {' · '}
        <span className={`cv-round-outcome__status${response.correct ? ' cv-round-outcome__status--correct' : ''}`}>
          {outcomeLabel(response)}
        </span>
      </p>
      {response.completed_at && response.answers?.disagreement && response.feedback && (
        <p className="cv-round-outcome__feedback">
          <strong>{I18n.t('courses.feedback')}</strong>
          <q>{response.feedback}</q>
        </p>
      )}
      {attempts.length > 0 && (
        <div className="cv-round-outcome__attempts">
          <span className="cv-round-outcome__attempts-label">
            {I18n.t('claim_verification.responses.attempts')}
          </span>
          <ol>
            {attempts.map((label, index) => <li key={index}>{label}</li>)}
          </ol>
        </div>
      )}
    </div>
  );
};

RoundOutcome.propTypes = {
  form: formPropType.isRequired,
  response: PropTypes.shape({
    legacy: PropTypes.bool,
    round_number: PropTypes.number,
    correct: PropTypes.bool,
    completed_at: PropTypes.string,
    skipped: PropTypes.bool,
    answers: PropTypes.shape({ disagreement: PropTypes.string }),
    feedback: PropTypes.string,
    attempts: PropTypes.arrayOf(PropTypes.shape({ verdict: PropTypes.string })),
  }).isRequired,
  roundCount: PropTypes.number.isRequired,
};

/*
  A student's end-of-exercise comments, asked once rather than with each
  claim. `comments` is the listing's entry for this student, if they left any.
*/
export const ExerciseComments = ({ comments, headingLevel }) => {
  if (!comments) { return null; }
  const Heading = `h${headingLevel}`;
  return (
    <section className="cv-exercise-comments">
      <Heading className="claim-verification-exercise__label">
        {I18n.t('claim_verification.form.other_comments_label')}
      </Heading>
      <p>{comments.comments}</p>
    </section>
  );
};

ExerciseComments.propTypes = {
  comments: PropTypes.shape({ comments: PropTypes.string }),
  headingLevel: PropTypes.oneOf([2, 3, 4, 5]).isRequired,
};

export default RoundOutcome;
