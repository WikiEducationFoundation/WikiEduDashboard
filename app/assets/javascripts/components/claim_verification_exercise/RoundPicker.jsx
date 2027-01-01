import React, { useState } from 'react';
import PropTypes from 'prop-types';

import ClaimVerificationAPI from '@components/common/ArticleViewer/claim_verification/ClaimVerificationAPI';
import { isStudentViewActive } from '~/app/assets/javascripts/utils/student_view';
import { stepHeading } from './steps';
import { claimsVerified } from './rounds';

// Why taking a claim failed. In an instructor's "View as student" the take is
// blocked before it's sent; otherwise 403 means the user isn't enrolled in
// this course, and any other failure is unexpected, so it gets the app's
// generic error copy.
const takeErrorMessage = (error) => {
  if (isStudentViewActive()) { return I18n.t('courses.student_view_action_blocked'); }
  if (error.status === 403) { return I18n.t('claim_verification.take_not_enrolled'); }
  return I18n.t('error_500.explanation');
};

/*
  Choosing a claim in one round of the exercise: the round's claims, each with
  its article, to take one on. The rounds hold different kinds of claim, but
  which kind is never said: that is the answer. Claims and article titles are
  data.

  `onReturnToClaim` is given only when the student already has a claim in this
  round, and is the way back to it without taking a different one.
*/
export const RoundPicker = ({
  headingRef, round, totalRounds, courseSlug, onTaken, onReturnToClaim
}) => {
  const [taking, setTaking] = useState(false);
  const [error, setError] = useState(null);

  const take = (claim) => {
    setTaking(true);
    setError(null);
    new ClaimVerificationAPI({ courseSlug }).take({ verificationClaimId: claim.id })
      .then(onTaken)
      .catch((takeError) => {
        setTaking(false);
        setError(takeErrorMessage(takeError));
      });
  };

  return (
    <div className="container narrow claim-verification-exercise">
      <div className="claim-verification-exercise__intro">
        <h1 ref={headingRef} tabIndex={-1}>{I18n.t('claim_verification.exercise_heading')}</h1>
        {/* The introduction belongs at the start; later rounds get straight to it. */}
        {round.number === 1 && !onReturnToClaim && (
          <>
            <p>{I18n.t('claim_verification.intro_p1')}</p>
            <p>{I18n.t('claim_verification.intro_p2')}</p>
            <p>{I18n.t('claim_verification.intro_p3')}</p>
          </>
        )}
        <p className="claim-verification-exercise__round">
          {claimsVerified(round.number - 1, totalRounds)}
        </p>
        <h2>{stepHeading('select_claim')}</h2>
      </div>
      {onReturnToClaim && (
        <div className="cv-preview-return">
          <button type="button" className="button" onClick={onReturnToClaim}>
            ← {I18n.t('claim_verification.back_to_claim')}
          </button>
        </div>
      )}
      {error && <p className="cv-form__error" role="alert">{error}</p>}
      <ul className="claim-verification-exercise__choices">
        {round.claims.map(claim => (
          <li key={claim.id} className="claim-verification-exercise__choice">
            {claim.article_title && (
              <p className="claim-verification-exercise__choice-article">{claim.article_title}</p>
            )}
            <blockquote
              id={`cv-choice-${claim.id}`}
              className="claim-verification-exercise__choice-text"
            >
              {claim.sentence}
            </blockquote>
            {/*
              Every button reads the same, so each is described by its claim:
              a screen reader says which claim it takes.
            */}
            <button
              type="button"
              className="button dark"
              onClick={() => take(claim)}
              disabled={taking}
              aria-describedby={`cv-choice-${claim.id}`}
            >
              {I18n.t('claim_verification.select_claim')}
            </button>
          </li>
        ))}
      </ul>
    </div>
  );
};

RoundPicker.propTypes = {
  headingRef: PropTypes.object.isRequired,
  round: PropTypes.shape({
    number: PropTypes.number.isRequired,
    claims: PropTypes.arrayOf(PropTypes.shape({
      id: PropTypes.number.isRequired,
      sentence: PropTypes.string.isRequired,
      article_title: PropTypes.string,
    })).isRequired,
  }).isRequired,
  totalRounds: PropTypes.number.isRequired,
  courseSlug: PropTypes.string.isRequired,
  onTaken: PropTypes.func.isRequired,
  // Present only when the student already has a claim in this round.
  onReturnToClaim: PropTypes.func,
};

export default RoundPicker;
