import '../testHelper';

const { TextEncoder, TextDecoder } = require('util');
global.TextEncoder = global.TextEncoder || TextEncoder;
global.TextDecoder = global.TextDecoder || TextDecoder;
global.IS_REACT_ACT_ENVIRONMENT = true;

const React = require('react');
const { createRoot } = require('react-dom/client');
const { act } = require('react-dom/test-utils');
const { Provider } = require('react-redux');
const { createStore, applyMiddleware } = require('redux');
const thunk = require('redux-thunk').default;
const reducer = require('../../app/assets/javascripts/reducers').default;
const ArticleViewerShell = require('../../app/assets/javascripts/components/common/ArticleViewer/containers/ArticleViewerShell.jsx').default;
const ArticleViewerAPI = require('../../app/assets/javascripts/components/common/ArticleViewer/utils/ArticleViewerAPI').default;

const mockFetchParsedArticle = jest.fn();
jest.mock('../../app/assets/javascripts/components/common/ArticleViewer/utils/ArticleViewerAPI', () => ({
  __esModule: true,
  default: jest.fn().mockImplementation(args => ({
    builder: args.builder,
    fetchParsedArticle: () => mockFetchParsedArticle(args.builder.article.title)
  }))
}));

describe('ArticleViewerShell failure recovery and URL handling', () => {
  const originalFetch = global.fetch;
  let container;
  let root;

  const renderViewer = async ({ article, parsedSettleSpy, showOnMount = false } = {}) => {
    const store = createStore(reducer, applyMiddleware(thunk));
    const useTestFeature = ({ parsedSettle }) => {
      if (parsedSettle) parsedSettleSpy?.(parsedSettle);
      return { html: null, legend: null, buttonLabel: null, pending: false };
    };

    await act(async () => {
      root.render(
        React.createElement(Provider, { store },
          React.createElement(ArticleViewerShell, {
            article,
            course: { id: 1, slug: 'Test/Course' },
            users: [],
            showOnMount,
            useHighlightFeature: useTestFeature
          }))
      );
    });
  };

  beforeEach(() => {
    mockFetchParsedArticle.mockReset();
    ArticleViewerAPI.mockClear();
    window.history.replaceState(null, null, '/courses/Test/Course/articles');
    container = document.createElement('div');
    document.body.appendChild(container);
    root = createRoot(container);
  });

  afterEach(async () => {
    await act(async () => { root.unmount(); });
    document.body.removeChild(container);
    global.fetch = originalFetch;
    jest.restoreAllMocks();
  });

  test('does not enter an infinite loop when parsed fetch fails on an unmoved article', async () => {
    mockFetchParsedArticle.mockRejectedValue(new Error('Requested page not found. [404]'));
    global.fetch = jest.fn().mockResolvedValue({
      ok: true,
      json: async () => ({ query: { pages: { 42: { pageid: 42, title: 'Deleted Article' } } } })
    });
    const parsedSettleSpy = jest.fn();

    await renderViewer({
      article: {
        id: 10,
        mw_page_id: 42,
        language: 'en',
        project: 'wikipedia',
        title: 'Deleted Article',
        url: 'https://en.wikipedia.org/wiki/Deleted_Article'
      },
      parsedSettleSpy,
      showOnMount: true
    });
    await act(async () => { await Promise.resolve(); });

    expect(mockFetchParsedArticle).toHaveBeenCalledTimes(1);
    expect(global.fetch).toHaveBeenCalledTimes(1);
    expect(parsedSettleSpy).toHaveBeenLastCalledWith(
      expect.objectContaining({ ok: false, message: 'Requested page not found. [404]' })
    );
    expect(container.querySelector('.loading')).toBeNull();
  });

  test('does not loop or spin endlessly when crossCheckArticleTitle fails', async () => {
    mockFetchParsedArticle.mockRejectedValue(new Error('Requested page not found. [404]'));
    global.fetch = jest.fn().mockRejectedValue(new Error('Network down'));

    await renderViewer({
      article: {
        id: 10,
        mw_page_id: 42,
        language: 'fr',
        project: 'wikipedia',
        title: 'Article_test',
        url: 'https://fr.wikipedia.org/wiki/Article_test'
      },
      showOnMount: true
    });
    await act(async () => { await Promise.resolve(); });

    expect(mockFetchParsedArticle).toHaveBeenCalledTimes(1);
    expect(global.fetch).toHaveBeenCalledWith(
      'https://fr.wikipedia.org/w/api.php?action=query&pageids=42&format=json&origin=*'
    );
    expect(container.querySelector('.loading')).toBeNull();
  });

  test('recovers once using the article wiki when moved, and stops if retry also fails', async () => {
    mockFetchParsedArticle
      .mockRejectedValueOnce(new Error('Requested page not found. [404]'))
      .mockResolvedValueOnce({
        fetched: true,
        parsedArticle: { html: '<p>Moved content</p>' }
      });

    global.fetch = jest.fn().mockResolvedValue({
      ok: true,
      json: async () => ({ query: { pages: { 77: { pageid: 77, title: 'Nouveau titre' } } } })
    });

    const article = {
      id: 15,
      mw_page_id: 77,
      language: 'fr',
      project: 'wikipedia',
      title: 'Ancien_titre',
      url: 'https://fr.wikipedia.org/wiki/Ancien_titre'
    };

    await renderViewer({ article, showOnMount: true });
    await act(async () => { await Promise.resolve(); });

    expect(global.fetch).toHaveBeenCalledWith(
      'https://fr.wikipedia.org/w/api.php?action=query&pageids=77&format=json&origin=*'
    );
    expect(mockFetchParsedArticle).toHaveBeenCalledTimes(2);
    expect(mockFetchParsedArticle).toHaveBeenNthCalledWith(1, 'Ancien_titre');
    expect(mockFetchParsedArticle).toHaveBeenNthCalledWith(2, 'Nouveau titre');
    expect(container.textContent).toContain('Moved content');
  });

  test('stops after one recovery attempt if fetching the moved title also fails', async () => {
    mockFetchParsedArticle.mockRejectedValue(new Error('Internal Server Error [500].'));
    global.fetch = jest.fn().mockResolvedValue({
      ok: true,
      json: async () => ({ query: { pages: { 77: { pageid: 77, title: 'New Title' } } } })
    });

    await renderViewer({
      article: {
        id: 15,
        mw_page_id: 77,
        language: 'en',
        project: 'wikipedia',
        title: 'Old Title',
        url: 'https://en.wikipedia.org/wiki/Old_Title'
      },
      showOnMount: true
    });
    await act(async () => { await Promise.resolve(); });

    expect(global.fetch).toHaveBeenCalledTimes(1);
    expect(mockFetchParsedArticle).toHaveBeenCalledTimes(2);
    expect(container.querySelector('.loading')).toBeNull();
  });

  test('preserves existing URL query parameters when opening and closing the viewer', async () => {
    window.history.replaceState(null, null, '/courses/Test/Course/articles?sort=views&filter=tracked');
    mockFetchParsedArticle.mockResolvedValue({
      fetched: true,
      parsedArticle: { html: '<p>Body</p>' }
    });

    await renderViewer({
      article: {
        id: 88,
        mw_page_id: 12,
        language: 'en',
        project: 'wikipedia',
        title: 'Sample',
        url: 'https://en.wikipedia.org/wiki/Sample'
      }
    });

    await act(async () => {
      container.querySelector('button.icon-article-viewer').click();
    });

    expect(window.location.search).toBe('?sort=views&filter=tracked&showArticle=88');

    await act(async () => {
      container.querySelector('button.icon-close').click();
    });

    expect(window.location.search).toBe('?sort=views&filter=tracked');
  });
});
