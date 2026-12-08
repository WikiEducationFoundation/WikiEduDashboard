import { fetchArticles } from '../../app/assets/javascripts/actions/articles_actions';
import { fetchWikidataLabelsForArticles } from '../../app/assets/javascripts/actions/wikidata_actions';
import {
  API_FAIL,
  DONE_REFRESHING_DATA,
  RECEIVE_ARTICLES,
  SORT_ARTICLES,
} from '../../app/assets/javascripts/constants';
import { ApiError } from '../../app/assets/javascripts/utils/request';

jest.mock('../../app/assets/javascripts/utils/log_error_message');
jest.mock('../../app/assets/javascripts/actions/wikidata_actions', () => ({
  fetchWikidataLabelsForArticles: jest.fn()
}));

const okJsonResponse = body => ({
  ok: true,
  status: 200,
  json: () => Promise.resolve(body),
  text: () => Promise.resolve(JSON.stringify(body)),
});

const errorResponse = ({ status, statusText, url, body }) => ({
  ok: false,
  status,
  statusText,
  url,
  json: () => Promise.resolve(body),
  text: () => Promise.resolve(typeof body === 'string' ? body : JSON.stringify(body)),
});

// A fake server holding `total` articles that understands the limit and
// after_article_id parameters of articles.json.
const mockServer = (total) => {
  // articles_course_id runs opposite to the article id, so the specs can tell them apart.
  const all = Array.from({ length: total }, (_, i) => ({ id: i + 1, articles_course_id: total - i }));
  global.fetch = jest.fn((url) => {
    const params = new URL(url).searchParams;
    const limit = Number(params.get('limit'));
    const afterArticleId = Number(params.get('after_article_id') || 0);
    const rows = all.filter(article => article.id > afterArticleId).slice(0, limit);
    return Promise.resolve(okJsonResponse({ course: { articles: rows } }));
  });
};

describe('fetchArticles', () => {
  const originalFetch = global.fetch;

  afterEach(() => {
    global.fetch = originalFetch;
    jest.clearAllMocks();
  });

  const receivedAction = async (limit) => {
    const dispatch = jest.fn();
    await fetchArticles('School/Course_(2026)', limit)(dispatch);
    return dispatch.mock.calls.map(call => call[0]).find(action => action.type === RECEIVE_ARTICLES);
  };

  it('requests articles in pages of 500 and combines them', async () => {
    mockServer(1200);
    const action = await receivedAction(1200);

    expect(global.fetch).toHaveBeenCalledTimes(3);
    expect(action.limit).toBe(1200);
    expect(action.data.course.articles).toHaveLength(1200);
    const ids = action.data.course.articles.map(article => article.id);
    expect(new Set(ids).size).toBe(1200);
  });

  it('sends the last article id as the cursor for the next page', async () => {
    mockServer(1200);
    await receivedAction(1200);

    expect(global.fetch.mock.calls[0][0]).not.toContain('after_article_id');
    expect(global.fetch.mock.calls[1][0]).toContain('after_article_id=500');
    expect(global.fetch.mock.calls[2][0]).toContain('after_article_id=1000');
  });

  it('stops when the course has fewer articles than requested', async () => {
    mockServer(700);
    const action = await receivedAction(1000);

    expect(global.fetch).toHaveBeenCalledTimes(2);
    expect(action.data.course.articles).toHaveLength(700);
  });

  it('can list more articles than the old 5000 cap', async () => {
    mockServer(6000);
    const action = await receivedAction(6000);

    expect(global.fetch).toHaveBeenCalledTimes(12);
    expect(action.data.course.articles).toHaveLength(6000);
  });

  it('dispatches API_FAIL with ApiError and skips RECEIVE_ARTICLES on HTTP errors', async () => {
    global.fetch = jest.fn(() => Promise.resolve(errorResponse({
      status: 500,
      statusText: 'Internal Server Error',
      url: 'http://localhost/courses/School/Course_(2026)/articles.json?limit=500',
      body: { message: 'Database unavailable' },
    })));
    const dispatch = jest.fn();

    await fetchArticles('School/Course_(2026)', 500, true)(dispatch);

    const actions = dispatch.mock.calls.map(call => call[0]);
    const actionTypes = actions.map(action => action.type);
    expect(actionTypes).toEqual([API_FAIL]);
    expect(actionTypes).not.toContain(RECEIVE_ARTICLES);
    expect(actionTypes).not.toContain(SORT_ARTICLES);
    expect(actionTypes).not.toContain(DONE_REFRESHING_DATA);
    expect(actions[0].data).toBeInstanceOf(ApiError);
    expect(actions[0].data).toMatchObject({
      status: 500,
      statusText: 'Internal Server Error',
      responseText: '{"message":"Database unavailable"}',
    });
    expect(fetchWikidataLabelsForArticles).not.toHaveBeenCalled();
  });

  it('aborts and dispatches API_FAIL if a subsequent page fails during pagination', async () => {
    const firstPage = Array.from({ length: 500 }, (_, i) => ({ id: i + 1 }));
    global.fetch = jest.fn()
      .mockResolvedValueOnce(okJsonResponse({ course: { articles: firstPage } }))
      .mockResolvedValueOnce(errorResponse({
        status: 503,
        statusText: 'Service Unavailable',
        url: 'http://localhost/courses/School/Course_(2026)/articles.json?limit=500&after_article_id=500',
        body: 'Service Unavailable',
      }));
    const dispatch = jest.fn();

    await fetchArticles('School/Course_(2026)', 1000)(dispatch);

    const actions = dispatch.mock.calls.map(call => call[0]);
    expect(global.fetch).toHaveBeenCalledTimes(2);
    expect(actions).toHaveLength(1);
    expect(actions[0].type).toBe(API_FAIL);
    expect(actions[0].data).toBeInstanceOf(ApiError);
    expect(actions[0].data.status).toBe(503);
    expect(fetchWikidataLabelsForArticles).not.toHaveBeenCalled();
  });

  it('preserves the original network error when fetch rejects', async () => {
    const networkError = new TypeError('Failed to fetch');
    global.fetch = jest.fn(() => Promise.reject(networkError));
    const dispatch = jest.fn();

    await fetchArticles('School/Course_(2026)', 500)(dispatch);

    expect(dispatch).toHaveBeenCalledTimes(1);
    expect(dispatch).toHaveBeenCalledWith({
      type: API_FAIL,
      data: networkError,
    });
  });

  it('preserves JSON parse errors instead of replacing them with a TypeError', async () => {
    const parseError = new SyntaxError('Unexpected token < in JSON');
    parseError.requestUrl = 'http://localhost/courses/School/Course_(2026)/articles.json?limit=500';
    global.fetch = jest.fn(() => Promise.resolve({
      ok: true,
      status: 200,
      json: () => Promise.reject(parseError),
    }));
    const dispatch = jest.fn();

    await fetchArticles('School/Course_(2026)', 500)(dispatch);

    expect(dispatch).toHaveBeenCalledTimes(1);
    expect(dispatch).toHaveBeenCalledWith({
      type: API_FAIL,
      data: parseError,
    });
  });
});
