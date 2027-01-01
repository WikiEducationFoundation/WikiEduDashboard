import React, { useEffect, useLayoutEffect, useRef, useState } from 'react';
import PropTypes from 'prop-types';
import { useDispatch } from 'react-redux';
import { useLocation } from 'react-router-dom';

import Loading from '@components/common/loading.jsx';
import { fetchTimeline } from '~/app/assets/javascripts/actions/timeline_actions';
import ClaimVerificationAPI from '@components/common/ArticleViewer/claim_verification/ClaimVerificationAPI';
import RoundPicker from './RoundPicker.jsx';
import TakenClaim from './TakenClaim.jsx';
import ExerciseComplete from './ExerciseComplete.jsx';
import ResponsesPage from './ResponsesPage.jsx';
import { currentRound } from './rounds';

/*
  The claim-verification exercise, as a nested route of the course SPA.
  `/verify_claim` is the exercise itself, for every role — instructors can walk
  through (and even complete) it exactly as a student would. The instructor
  view of everyone's submissions starts at its own sub-page,
  `/verify_claim/responses`, linked from the timeline module row (the JSON
  behind it is instructor-gated server-side), which forwards to the
  Assignments tab grader where the course has one.

  The exercise is three rounds (config/claim_verification_rounds.yml), done in
  order: in each the student chooses one of the round's claims (RoundPicker),
  then finds its source and checks verdicts on it until the round is done
  (TakenClaim). "Next" then loads the following round, and after the last the
  exercise is complete (ExerciseComplete).

  The exercise fetches state on load, after each round and when returning
  from the picker to the current claim. Taking a claim and checking verdicts
  update it in place. "Choose a different claim" returns to the round's
  picker without giving up the claim until the student takes another.
*/
const loadFailed = { rounds: [], failed: true };

const ClaimVerificationExercise = ({ course }) => {
  const [state, setState] = useState(null);
  const [choosing, setChoosing] = useState(false);
  const responsesPage = useLocation().pathname.endsWith('/responses');
  const dispatch = useDispatch();

  const load = () => (
    new ClaimVerificationAPI({ courseSlug: course.slug }).fetchState()
      .then(setState)
      .catch(() => setState(loadFailed))
  );

  useEffect(() => {
    if (responsesPage) { return; }
    load();
  }, [course.slug, responsesPage]);

  // Internal transitions replace the whole screen without changing the URL.
  // Leave initial page focus alone, and move it only when the heading changes.
  const headingRef = useRef(null);
  const previousHeading = useRef(null);
  useLayoutEffect(() => {
    const heading = headingRef.current;
    if (!heading || heading === previousHeading.current) { return; }
    if (previousHeading.current) {
      heading.scrollIntoView({ block: 'start', behavior: 'instant' });
      heading.focus({ preventScroll: true });
    }
    previousHeading.current = heading;
  });

  if (responsesPage) { return <ResponsesPage course={course} />; }
  if (!state) { return <Loading />; }

  const round = currentRound(state);
  // The rounds only go missing if they can't be loaded or aren't configured.
  if (state.failed || (!round && !state.complete)) {
    return (
      <div className="container narrow claim-verification-exercise">
        <p role="alert">{I18n.t('system_stats.errors.fetch_failed')}</p>
      </div>
    );
  }

  const afterTaken = ({ assignment, response }) => {
    setState(prev => ({ ...prev, assignment, response: response || null }));
    setChoosing(false);
  };

  const afterChecked = ({ response, exercise_complete: exerciseComplete }) => {
    setState(prev => ({ ...prev, response }));
    // Finishing the last round completed the exercise's training module;
    // refresh the timeline store so navigating back there shows it complete
    // without a page reload.
    if (exerciseComplete) { dispatch(fetchTimeline(course.slug)); }
  };

  // A skip can clear the saved verdict while keeping the claim assigned.
  // Returning from the picker needs fresh state just like advancing a round.
  const reload = () => {
    setState(null);
    setChoosing(false);
    load();
  };

  if (state.complete) {
    return (
      <ExerciseComplete
        headingRef={headingRef}
        rounds={state.rounds}
        form={state.form}
        comments={state.comments}
        courseSlug={course.slug}
        onCommentsSaved={comments => setState(prev => ({ ...prev, comments }))}
      />
    );
  }

  if (state.assignment && !choosing) {
    return (
      <TakenClaim
        headingRef={headingRef}
        key={state.assignment.claim.id}
        assignment={state.assignment}
        form={state.form}
        response={state.response}
        courseSlug={course.slug}
        round={round.number}
        totalRounds={state.rounds.length}
        onChooseDifferent={() => setChoosing(true)}
        onChecked={afterChecked}
        onReload={reload}
      />
    );
  }

  return (
    <RoundPicker
      headingRef={headingRef}
      round={round}
      totalRounds={state.rounds.length}
      courseSlug={course.slug}
      onTaken={afterTaken}
      onReturnToClaim={state.assignment ? reload : null}
    />
  );
};

ClaimVerificationExercise.propTypes = {
  course: PropTypes.shape({
    id: PropTypes.number,
    slug: PropTypes.string.isRequired,
  }).isRequired,
};

export default ClaimVerificationExercise;
