import { crossCheckArticleTitle, fetchArticleDetails } from '../../app/assets/javascripts/actions/article_actions';
import { API_FAIL, RECEIVE_ARTICLE_DETAILS, UPDATE_ARTICLE_TITLE_AND_URL } from '../../app/assets/javascripts/constants';
import API from '../../app/assets/javascripts/utils/api.js';
import { getRevisionRange } from '../../app/assets/javascripts/utils/mediawiki_revisions_utils';

jest.mock('../../app/assets/javascripts/utils/api.js', () => ({
  fetchArticleDetails: jest.fn()
}));
jest.mock('../../app/assets/javascripts/utils/mediawiki_revisions_utils', () => ({
  getRevisionRange: jest.fn()
}));

describe('fetchArticleDetails', () => {
  const details = {
    startDate: '2026-08-25T00:00:00.000Z',
    endDate: '2026-12-12T23:59:59.000Z',
    articleTitle: 'Example_article',
    apiUrl: 'https://en.wikipedia.org/w/api.php',
    editors: []
  };

  const run = async (articles) => {
    const dispatch = jest.fn(action => (typeof action === 'function' ? action(dispatch) : action));
    const getState = () => ({ articles: { articles } });
    await fetchArticleDetails(7, 20)(dispatch, getState);
    return dispatch.mock.calls.map(call => call[0]);
  };

  beforeEach(() => {
    API.fetchArticleDetails.mockResolvedValue({ article_details: details });
  });

  it('delivers the details when there are revisions', async () => {
    const revisionRange = { first_revision: { revid: 1 }, last_revision: { revid: 2 } };
    getRevisionRange.mockResolvedValue(revisionRange);

    const actions = await run([]);

    expect(actions).toContainEqual({ type: RECEIVE_ARTICLE_DETAILS, articleId: 7, details, revisionRange });
  });

  it('delivers the details when there are no revisions and the article is not among the course articles', async () => {
    const revisionRange = { first_revision: undefined, last_revision: undefined };
    getRevisionRange.mockResolvedValue(revisionRange);

    const actions = await run([{ id: 99, title: 'Other', mw_page_id: 5 }]);

    expect(actions).toContainEqual({ type: RECEIVE_ARTICLE_DETAILS, articleId: 7, details, revisionRange });
  });

  it('cross-checks using details.apiUrl and passes resolved title when no revisions are found', async () => {
    const frDetails = {
      ...details,
      articleTitle: 'Ancien_titre',
      apiUrl: 'https://fr.wikipedia.org/w/api.php'
    };
    API.fetchArticleDetails.mockResolvedValue({ article_details: frDetails });
    getRevisionRange
      .mockResolvedValueOnce({ first_revision: undefined, last_revision: undefined })
      .mockResolvedValueOnce({ first_revision: { revid: 10 }, last_revision: { revid: 11 } });

    global.fetch = jest.fn().mockResolvedValue({
      ok: true,
      json: async () => ({ query: { pages: { 42: { pageid: 42, title: 'Nouveau titre' } } } })
    });

    const actions = await run([{ id: 7, title: 'Ancien_titre', mw_page_id: 42, language: 'fr', project: 'wikipedia' }]);

    expect(global.fetch).toHaveBeenCalledWith(
      'https://fr.wikipedia.org/w/api.php?action=query&pageids=42&format=json&origin=*'
    );
    expect(actions).toContainEqual({
      type: UPDATE_ARTICLE_TITLE_AND_URL,
      payload: {
        articleId: 7,
        title: 'Nouveau titre',
        url: 'https://fr.wikipedia.org/wiki/Nouveau_titre'
      }
    });
    expect(getRevisionRange).toHaveBeenLastCalledWith(
      'https://fr.wikipedia.org/w/api.php',
      'Nouveau titre',
      frDetails.editors,
      frDetails.startDate,
      frDetails.endDate
    );
    expect(actions).toContainEqual({
      type: RECEIVE_ARTICLE_DETAILS,
      articleId: 7,
      details: frDetails,
      revisionRange: { first_revision: { revid: 10 }, last_revision: { revid: 11 } }
    });
  });
});

describe('crossCheckArticleTitle', () => {
  const originalFetch = global.fetch;

  afterEach(() => {
    global.fetch = originalFetch;
    jest.restoreAllMocks();
  });

  it('uses the article wiki domain instead of hardcoding en.wikipedia.org', async () => {
    global.fetch = jest.fn().mockResolvedValue({
      ok: true,
      json: async () => ({ query: { pages: { 99: { pageid: 99, title: 'Q42' } } } })
    });
    const dispatch = jest.fn();

    const title = await crossCheckArticleTitle(12, 'OldItem', 99, { project: 'wikidata' })(dispatch);

    expect(global.fetch).toHaveBeenCalledWith(
      'https://www.wikidata.org/w/api.php?action=query&pageids=99&format=json&origin=*'
    );
    expect(title).toBe('Q42');
    expect(dispatch).toHaveBeenCalledWith({
      type: UPDATE_ARTICLE_TITLE_AND_URL,
      payload: {
        articleId: 12,
        title: 'Q42',
        url: 'https://www.wikidata.org/wiki/Q42'
      }
    });
  });

  it('returns the original title without fetching when mw_page_id is missing', async () => {
    global.fetch = jest.fn();
    const dispatch = jest.fn();

    const title = await crossCheckArticleTitle(12, 'Some_Article', null, { language: 'es', project: 'wikipedia' })(dispatch);

    expect(global.fetch).not.toHaveBeenCalled();
    expect(title).toBe('Some_Article');
    expect(dispatch).not.toHaveBeenCalled();
  });

  it('returns original title without dispatching when only spaces vs underscores differ', async () => {
    global.fetch = jest.fn().mockResolvedValue({
      ok: true,
      json: async () => ({ query: { pages: { 55: { pageid: 55, title: 'Nancy Tuana' } } } })
    });
    const dispatch = jest.fn();

    const title = await crossCheckArticleTitle(12, 'Nancy_Tuana', 55, { language: 'en', project: 'wikipedia' })(dispatch);

    expect(title).toBe('Nancy_Tuana');
    expect(dispatch).not.toHaveBeenCalled();
  });

  it('dispatches API_FAIL and returns null on HTTP failure', async () => {
    global.fetch = jest.fn().mockResolvedValue({ ok: false, status: 503 });
    const dispatch = jest.fn();

    const title = await crossCheckArticleTitle(12, 'Broken', 55, { language: 'en', project: 'wikipedia' })(dispatch);

    expect(title).toBeNull();
    expect(dispatch).toHaveBeenCalledWith(expect.objectContaining({ type: API_FAIL }));
  });
});
