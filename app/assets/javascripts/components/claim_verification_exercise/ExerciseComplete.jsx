import React, { useState } from 'react';
import PropTypes from 'prop-types';

import ClaimVerificationAPI from '@components/common/ArticleViewer/claim_verification/ClaimVerificationAPI';
import ResponseSummary from './ResponseSummary.jsx';
import { TextQuestion } from './FormSteps.jsx';
import { formPropType } from './formDefinition';
import { claimsVerified, roundProgress } from './rounds';

// The end-of-exercise comments box. It reuses the question's copy from when it
// was asked with every claim (it is retired from the per-claim form).
const commentsQuestion = () => ({
  id: 'other_comments',
  label: `${I18n.t('claim_verification.form.other_comments_label')} ${I18n.t('course_applications.optional')}`,
});

/*
  The end of the exercise: each round's claim and the student's answers on it,
  then the comments box, asked once here rather than with every claim. The
  comments are optional and can be changed after saving.
*/
export const ExerciseComplete = ({
  headingRef, rounds, form, comments, courseSlug, onCommentsSaved
}) => {
  const [text, setText] = useState(comments || '');
  const [editing, setEditing] = useState(!comments);
  const [saving, setSaving] = useState(false);
  const [failed, setFailed] = useState(false);

  const save = (event) => {
    event.preventDefault();
    setSaving(true);
    setFailed(false);
    new ClaimVerificationAPI({ courseSlug }).saveComments(text).then((result) => {
      setSaving(false);
      setEditing(false);
      onCommentsSaved(result.comments);
    }).catch(() => {
      setSaving(false);
      setFailed(true);
    });
  };

  return (
    <div className="container narrow claim-verification-exercise">
      <div className="claim-verification-exercise__intro">
        <h1 ref={headingRef} tabIndex={-1}>{I18n.t('claim_verification.exercise_heading')}</h1>
        <p className="claim-verification-exercise__round">
          {I18n.t('training_status.completed')} · {claimsVerified(rounds.length, rounds.length)}
        </p>
      </div>

      {rounds.filter(round => round.response).map(round => (
        <section className="claim-verification-exercise__round-summary" key={round.number}>
          <h2>{roundProgress(round.number, rounds.length)}</h2>
          <blockquote className="claim-verification-exercise__choice-text">
            {round.response.claim.sentence}
          </blockquote>
          <ResponseSummary form={form} response={round.response} />
        </section>
      ))}

      <section className="cv-form__step">
        {editing ? (
          <form onSubmit={save}>
            <TextQuestion question={commentsQuestion()} value={text} onChange={setText} />
            <div className="cv-form__actions">
              <button type="submit" className="button dark" disabled={saving || !text.trim()}>
                {I18n.t('claim_verification.form.save_comments')}
              </button>
            </div>
          </form>
        ) : (
          <div className="cv-response">
            <dl className="cv-response__answers">
              <div className="cv-response__answer">
                <dt>{commentsQuestion().label}</dt>
                <dd>{comments}</dd>
              </div>
            </dl>
            <button type="button" className="button" onClick={() => setEditing(true)}>
              {I18n.t('claim_verification.form.edit_response')}
            </button>
          </div>
        )}
        {failed && (
          <p className="cv-form__error" role="alert">
            {I18n.t('claim_verification.form.submit_failed')}
          </p>
        )}
      </section>
    </div>
  );
};

ExerciseComplete.propTypes = {
  headingRef: PropTypes.object.isRequired,
  rounds: PropTypes.arrayOf(PropTypes.shape({
    number: PropTypes.number.isRequired,
    response: PropTypes.object,
  })).isRequired,
  form: formPropType.isRequired,
  comments: PropTypes.string,
  courseSlug: PropTypes.string.isRequired,
  onCommentsSaved: PropTypes.func.isRequired,
};

export default ExerciseComplete;
