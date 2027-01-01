import { batch } from 'react-redux';
import { API_FAIL, ENTER_STUDENT_VIEW, EXIT_STUDENT_VIEW, RECEIVE_COURSE, RECEIVE_USERS } from '../constants';
import { getCanViewAsStudent } from '../selectors';
import API from '../utils/api';
import { readStoredStudentView, setStudentViewActive, storeStudentView } from '../utils/student_view';

// A later switch or leaving the course makes in-flight responses obsolete.
let viewVersion = 0;

// Called before the course page's first fetch, so a reload in student view
// requests student data from the start. Whether the user may use student view
// isn't known until the course and users load; the selectors check that.
// Student view is saved per course, so it's switched off for a course where it
// wasn't left on.
export const restoreStudentView = courseSlug => (dispatch) => {
  viewVersion += 1;
  const stored = readStoredStudentView(courseSlug);
  setStudentViewActive(stored);
  dispatch({ type: stored ? ENTER_STUDENT_VIEW : EXIT_STUDENT_VIEW });
};

// Called when the course page unmounts, so pages reached from it without a
// reload don't block writes. The course's saved choice is kept.
export const leaveStudentView = () => (dispatch) => {
  viewVersion += 1;
  setStudentViewActive(false);
  dispatch({ type: EXIT_STUDENT_VIEW });
};

const switchView = (courseSlug, asStudent) => async (dispatch, getState) => {
  const version = ++viewVersion;
  const applyView = () => {
    storeStudentView(courseSlug, asStudent);
    setStudentViewActive(asStudent);
    dispatch({ type: asStudent ? ENTER_STUDENT_VIEW : EXIT_STUDENT_VIEW });
  };

  // A former instructor has no switch to retry with. Clear the restored
  // preview immediately so a failed refresh can't leave writes blocked.
  const lostAccess = !asStudent && !getCanViewAsStudent(getState());
  if (lostAccess) applyView();

  let responses;
  try {
    responses = await Promise.all([
      API.fetch(courseSlug, 'course', asStudent),
      API.fetch(courseSlug, 'users', asStudent)
    ]);
  } catch (data) {
    if (version === viewVersion) dispatch({ type: API_FAIL, data });
    return false;
  }
  if (version !== viewVersion) return false;

  const [course, users] = responses;
  // For a manual switch, change the view only when both responses are ready.
  batch(() => {
    dispatch({ type: RECEIVE_COURSE, data: course });
    dispatch({ type: RECEIVE_USERS, data: users });
    if (!lostAccess) applyView();
  });
  return true;
};

export const enterStudentView = courseSlug => switchView(courseSlug, true);
export const exitStudentView = courseSlug => switchView(courseSlug, false);
