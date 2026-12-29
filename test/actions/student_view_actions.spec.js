import '../testHelper';
import API from '../../app/assets/javascripts/utils/api';
import {
  enterStudentView, exitStudentView, leaveStudentView, restoreStudentView
} from '../../app/assets/javascripts/actions/student_view_actions';
import {
  isBlockedInStudentView, isStudentViewActive, readStoredStudentView, storeStudentView
} from '../../app/assets/javascripts/utils/student_view';
import {
  API_FAIL, ENTER_STUDENT_VIEW, EXIT_STUDENT_VIEW, INSTRUCTOR_ROLE, RECEIVE_COURSE, RECEIVE_USERS, STUDENT_ROLE
} from '../../app/assets/javascripts/constants';

describe('switching student view', () => {
  const slug = 'school/title';
  const course = { course: { passcode: '****' } };
  const users = { course: { users: [] } };
  const stateFor = role => ({
    currentUserFromHtml: { id: 1 },
    course: { type: 'ClassroomProgramCourse' },
    users: { users: [{ id: 1, role }], isLoaded: true },
    viewAsStudent: true
  });
  let fetch;
  let dispatch;

  beforeEach(() => {
    fetch = jest.spyOn(API, 'fetch');
    dispatch = jest.fn();
  });

  afterEach(() => {
    fetch.mockRestore();
    leaveStudentView()(dispatch);
    storeStudentView(slug, false);
  });

  test('waits for the roster even when the course arrives first', async () => {
    let releaseUsers;
    fetch.mockResolvedValueOnce(course)
      .mockReturnValueOnce(new Promise((resolve) => { releaseUsers = resolve; }));
    const switching = enterStudentView(slug)(dispatch);
    await Promise.resolve();

    expect(dispatch).not.toHaveBeenCalled();
    expect(isStudentViewActive()).toBe(false);
    expect(readStoredStudentView(slug)).toBe(false);

    releaseUsers(users);
    await switching;
    expect(dispatch).toHaveBeenCalledWith({ type: RECEIVE_COURSE, data: course });
    expect(dispatch).toHaveBeenCalledWith({ type: RECEIVE_USERS, data: users });
    expect(dispatch).toHaveBeenCalledWith({ type: ENTER_STUDENT_VIEW });
    expect(isStudentViewActive()).toBe(true);
    expect(readStoredStudentView(slug)).toBe(true);
  });

  test('a failed entry leaves the instructor view intact and can be retried', async () => {
    const error = { error: { statusText: 'Unavailable' } };
    fetch.mockRejectedValueOnce(error).mockResolvedValueOnce(users);
    expect(await enterStudentView(slug)(dispatch)).toBe(false);
    expect(dispatch).toHaveBeenCalledTimes(1);
    expect(dispatch).toHaveBeenCalledWith({ type: API_FAIL, data: error });
    expect(isStudentViewActive()).toBe(false);
    expect(readStoredStudentView(slug)).toBe(false);

    fetch.mockResolvedValueOnce(course).mockResolvedValueOnce(users);
    expect(await enterStudentView(slug)(dispatch)).toBe(true);
    expect(isStudentViewActive()).toBe(true);
  });

  test('a failed exit keeps student permissions and discards the instructor data', async () => {
    fetch.mockResolvedValueOnce(course).mockResolvedValueOnce(users);
    await enterStudentView(slug)(dispatch);
    dispatch.mockClear();

    const error = { error: { statusText: 'Unavailable' } };
    fetch.mockResolvedValueOnce({ course: { passcode: 'pizza' } }).mockRejectedValueOnce(error);
    await exitStudentView(slug)(dispatch, () => stateFor(INSTRUCTOR_ROLE));

    expect(dispatch).toHaveBeenCalledTimes(1);
    expect(dispatch).toHaveBeenCalledWith({ type: API_FAIL, data: error });
    expect(isStudentViewActive()).toBe(true);
    expect(readStoredStudentView(slug)).toBe(true);
  });

  test('losing the instructor role clears a restored preview even if the roster refresh fails', async () => {
    storeStudentView(slug, true);
    restoreStudentView(slug)(dispatch);
    const leaveCourseBlocked = () => isBlockedInStudentView('DELETE', `/courses/${slug}/user.json`);
    expect(leaveCourseBlocked()).toBe(true);

    const error = { error: { statusText: 'Unavailable' } };
    fetch.mockResolvedValueOnce(course).mockRejectedValueOnce(error);
    const refresh = exitStudentView(slug)(dispatch, () => stateFor(STUDENT_ROLE));
    expect(leaveCourseBlocked()).toBe(false);
    await refresh;

    expect(leaveCourseBlocked()).toBe(false);
    expect(readStoredStudentView(slug)).toBe(false);
    expect(dispatch).toHaveBeenCalledWith({ type: EXIT_STUDENT_VIEW });
    expect(dispatch).toHaveBeenCalledWith({ type: API_FAIL, data: error });
  });

  test('leaving the course discards pending responses', async () => {
    fetch.mockResolvedValueOnce(course).mockResolvedValueOnce(users);
    const switching = enterStudentView(slug)(dispatch);
    leaveStudentView()(dispatch);
    dispatch.mockClear();
    await switching;

    expect(dispatch).not.toHaveBeenCalled();
    expect(isStudentViewActive()).toBe(false);
    expect(readStoredStudentView(slug)).toBe(false);
  });
});
