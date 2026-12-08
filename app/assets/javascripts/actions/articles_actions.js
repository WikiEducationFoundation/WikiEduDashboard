import * as types from '../constants';
import { fetchWikidataLabelsForArticles } from './wikidata_actions';
import request, { ensureOk } from '../utils/request';

// The server returns at most this many articles per request. Asking for more
// than that at once is what used to make large courses hit the article cap.
const ARTICLES_PAGE_SIZE = 500;

const fetchArticlesPage = async (courseId, pageSize, afterArticleId, userId) => {
  const afterParam = afterArticleId ? `&after_article_id=${afterArticleId}` : '';
  const userParam = userId ? `&user_id=${userId}` : '';
  const response = await request(`/courses/${courseId}/articles.json?limit=${pageSize}${afterParam}${userParam}`);
  await ensureOk(response);
  return response.json();
};

// Loads up to `limit` articles one page at a time, using the article id
// of the last article received as the cursor for the next page.
const fetchArticlesPromise = async (courseId, limit) => {
  let articles = [];
  let response = { course: {} };
  while (articles.length < limit) {
    const pageSize = Math.min(ARTICLES_PAGE_SIZE, limit - articles.length);
    const afterArticleId = articles.length ? articles[articles.length - 1].id : null;
    const pageResponse = await fetchArticlesPage(courseId, pageSize, afterArticleId);
    const page = pageResponse.course.articles;
    response = pageResponse;
    articles = articles.concat(page);
    if (page.length < pageSize) { break; }
  }
  return { ...response, course: { ...response.course, articles } };
};

export const fetchArticles = (courseId, limit, refresh = false) => {
  return (dispatch) => {
    return fetchArticlesPromise(courseId, limit)
      .then((resp) => {
        dispatch({
          type: types.RECEIVE_ARTICLES,
          data: resp,
          limit,
        });
        dispatch({
          type: types.SORT_ARTICLES,
          key: 'character_sum',
          refresh,
        });
        if (refresh) {
          dispatch({ type: types.DONE_REFRESHING_DATA });
        }
        // Now that we received the articles data, query wikidata.org for the labels
        // of any Wikidata entries that are among the articles.
        fetchWikidataLabelsForArticles(resp.course.articles, dispatch);
      })
      .catch((error) => {
        dispatch({ type: types.API_FAIL, data: error });
      });
  };
};

// Loads the next page of articles after the ones already loaded. The cursor is
// the highest article id loaded, not the last row of the list, because
// the user can sort the list in any order.
export const fetchMoreArticles = (courseId) => {
  return (dispatch, getState) => {
    const loaded = getState().articles.articles;
    const afterArticleId = loaded.reduce((max, article) => Math.max(max, article.id || 0), 0);
    return fetchArticlesPage(courseId, ARTICLES_PAGE_SIZE, afterArticleId)
      .then((resp) => {
        const page = resp.course.articles;
        dispatch({
          type: types.RECEIVE_MORE_ARTICLES,
          data: resp,
          pageSize: ARTICLES_PAGE_SIZE,
        });
        fetchWikidataLabelsForArticles(page, dispatch);
      })
      .catch((error) => {
        dispatch({ type: types.API_FAIL, data: error });
      });
  };
};

// Loads the first page of the articles one student edited. They are kept per
// student, apart from state.articles, so the course-wide "See more" is unaffected.
export const fetchStudentArticles = (courseId, userId) => {
  return (dispatch, getState) => {
    // Don't refetch a student's articles if they are already in the store.
    if (getState().studentArticles[userId]) { return; }

    return fetchArticlesPage(courseId, ARTICLES_PAGE_SIZE, null, userId)
      .then((resp) => {
        const page = resp.course.articles;
        dispatch({
          type: types.RECEIVE_STUDENT_ARTICLES,
          data: resp,
          userId,
          pageSize: ARTICLES_PAGE_SIZE,
        });
        fetchWikidataLabelsForArticles(page, dispatch);
      })
      .catch((error) => {
        dispatch({ type: types.API_FAIL, data: error });
      });
  };
};

// Loads the next page of one student's articles. The cursor is the highest
// article id in that student's own list.
export const fetchMoreStudentArticles = (courseId, userId) => {
  return (dispatch, getState) => {
    const loaded = getState().studentArticles[userId]?.articles || [];
    const afterArticleId = loaded.reduce((max, article) => Math.max(max, article.id || 0), 0);
    return fetchArticlesPage(courseId, ARTICLES_PAGE_SIZE, afterArticleId, userId)
      .then((resp) => {
        const page = resp.course.articles;
        dispatch({
          type: types.RECEIVE_MORE_STUDENT_ARTICLES,
          data: resp,
          userId,
          pageSize: ARTICLES_PAGE_SIZE,
        });
        fetchWikidataLabelsForArticles(page, dispatch);
      })
      .catch((error) => {
        dispatch({ type: types.API_FAIL, data: error });
      });
  };
};

export const sortArticles = (key, refresh) => ({
  type: types.SORT_ARTICLES,
  key,
  refresh,
});

export const filterArticles = wiki => ({
  type: types.SET_PROJECT_FILTER,
  wiki,
});

export const filterNewness = newness => ({
  type: types.SET_NEWNESS_FILTER,
  newness,
});

export const filterTrackedStatus = trackedStatus => ({
  type: types.SET_TRACKED_STATUS_FILTER,
  trackedStatus,
});
