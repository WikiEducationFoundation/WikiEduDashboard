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
const useAuthorshipHighlighting = require('../../app/assets/javascripts/components/common/ArticleViewer/hooks/useAuthorshipHighlighting').default;

// The two authorship requests, answered by each test in the order it chooses.
const deferred = () => {
  const handlers = {};
  const promise = new Promise((resolve, reject) => {
    handlers.resolve = resolve;
    handlers.reject = reject;
  });
  return { promise, ...handlers };
};
let mockWhoColorRequest;
let mockUserIdsRequest;

jest.mock('../../app/assets/javascripts/components/common/ArticleViewer/authorship/AuthorshipAPI', () => ({
  __esModule: true,
  default: jest.fn().mockImplementation(() => ({
    fetchWhocolorHtml: () => mockWhoColorRequest.promise,
    fetchUserIds: () => mockUserIdsRequest.promise
  }))
}));

const TestComponent = ({ article, users, assignedUsers, isOpen, revisionId = null, parsedSettle = null, showArticleFinder = false }) => {
  const result = useAuthorshipHighlighting({
    article,
    users,
    assignedUsers,
    showArticleFinder,
    isOpen,
    revisionId,
    parsedSettle,
    fetchArticleDetails: jest.fn(),
    requestTitleVerification: jest.fn()
  });

  return (
    <div id="test-hook-result">
      {result.legend ? 'Has Legend' : 'No Legend'}
      <div id="pending">{result.pending ? 'pending' : 'settled'}</div>
      <div id="html">{result.html || ''}</div>
      <div id="legend">{result.legend}</div>
    </div>
  );
};

describe('useAuthorshipHighlighting hook', () => {
  test('handles null users list gracefully without crashing', () => {
    const store = createStore(reducer, applyMiddleware(thunk));
    const container = document.createElement('div');
    document.body.appendChild(container);

    const article = { language: 'en', project: 'wikipedia', title: 'Test' };

    expect(() => {
      act(() => {
        createRoot(container).render(
          React.createElement(Provider, { store },
            React.createElement(TestComponent, { article, users: null, assignedUsers: null, isOpen: true }))
        );
      });
    }).not.toThrow();

    document.body.removeChild(container);
  });

  test('handles empty users list ([]) gracefully without crashing', () => {
    const store = createStore(reducer, applyMiddleware(thunk));
    const container = document.createElement('div');
    document.body.appendChild(container);

    const article = { language: 'en', project: 'wikipedia', title: 'Test' };

    expect(() => {
      act(() => {
        createRoot(container).render(
          React.createElement(Provider, { store },
            React.createElement(TestComponent, { article, users: [], assignedUsers: [], isOpen: true }))
        );
      });
    }).not.toThrow();

    document.body.removeChild(container);
  });
});

// WhoColor and the user-id lookup are two independent requests. Highlighting
// uses the ids, so it must wait for whichever answers last (#7195).
describe('useAuthorshipHighlighting hook: WhoColor and user-id ordering', () => {
  const article = { language: 'en', project: 'wikipedia', title: 'Test' };
  const users = [{ username: 'Ragesoss' }];
  const whoColorResponse = {
    html: '<span class="editor-token token-editor-123">text</span>',
    tokens: [[0, 'text', 1, 0, 0, '123', 0]]
  };
  const userIdsResponse = { query: { users: [{ userid: 123, name: 'Ragesoss' }] } };

  let container;
  let root;

  const pending = () => container.querySelector('#pending').textContent;
  const html = () => container.querySelector('#html').textContent;

  const render = async (props) => {
    const store = createStore(reducer, applyMiddleware(thunk));
    await act(async () => {
      root.render(
        React.createElement(Provider, { store },
          React.createElement(TestComponent, { article, isOpen: true, parsedSettle: { ok: true, id: 1 }, ...props }))
      );
    });
  };

  beforeEach(() => {
    mockWhoColorRequest = deferred();
    mockUserIdsRequest = deferred();
    container = document.createElement('div');
    document.body.appendChild(container);
    root = createRoot(container);
  });

  afterEach(async () => {
    await act(async () => { root.unmount(); });
    document.body.removeChild(container);
  });

  test.each([
    ['has no text', { html: '<p>Earlier version</p>', tokens: [] }, 'users.no_highlighting'],
    ['has text that cannot be highlighted', {
      html: '<p>text</p>', tokens: whoColorResponse.tokens
    }, 'users.contributions_not_highlighted'],
    ['has ID 123 but only editor 1230 has text', {
      html: '<span class="editor-token token-editor-1230">other</span>',
      tokens: [[0, 'other', 1, 0, 0, '1230', 0]]
    }, 'users.no_highlighting']
  ])('updates the legend when the editor %s in another revision', async (_, earlierRevision, message) => {
    const activeEditor = () => container.querySelector('#legend .user-legend-name');
    const scrollButton = () => container.querySelector('#legend .article-viewer-legend-button');

    await render({ users });
    await act(async () => {
      mockUserIdsRequest.resolve(userIdsResponse);
      mockWhoColorRequest.resolve(whoColorResponse);
    });
    expect(activeEditor()).not.toBeNull();
    expect(scrollButton()).not.toBeNull();

    mockWhoColorRequest = deferred();
    await render({ users, revisionId: 42, parsedSettle: { ok: true, id: 2 } });
    await act(async () => { mockWhoColorRequest.resolve(earlierRevision); });

    expect(html()).toBe(earlierRevision.html);
    expect(activeEditor()).toBeNull();
    expect(scrollButton()).toBeNull();
    expect(container.querySelector('#legend .tooltip').textContent)
      .toBe(I18n.t(message, { editor: 'Ragesoss', username: 'Ragesoss' }));
  });

  test('waits for the user ids when WhoColor answers first', async () => {
    await render({ users });

    await act(async () => { mockWhoColorRequest.resolve(whoColorResponse); });
    expect(pending()).toEqual('pending');
    expect(html()).not.toContain('title="Ragesoss"');

    await act(async () => { mockUserIdsRequest.resolve(userIdsResponse); });
    expect(pending()).toEqual('settled');
    expect(html()).toContain('title="Ragesoss" class="editor-token token-editor-123');
  });

  test('highlights as soon as WhoColor answers when the user ids are already in', async () => {
    await render({ users });

    await act(async () => { mockUserIdsRequest.resolve(userIdsResponse); });
    expect(pending()).toEqual('pending');

    await act(async () => { mockWhoColorRequest.resolve(whoColorResponse); });
    expect(pending()).toEqual('settled');
    expect(html()).toContain('title="Ragesoss" class="editor-token token-editor-123');
  });

  test('still shows the article and clears the spinner when the user-id lookup fails', async () => {
    await render({ users });

    await act(async () => { mockWhoColorRequest.resolve(whoColorResponse); });
    expect(pending()).toEqual('pending');

    await act(async () => { mockUserIdsRequest.reject(new Error('lookup failed')); });
    expect(pending()).toEqual('settled');
    expect(html()).toContain('token-editor-123');
    expect(html()).not.toContain('title="Ragesoss"');
  });

  test('highlights the assigned students when no course editors are known', async () => {
    // An assigned article no one in the course has edited, as on the Students tab.
    await render({ users: [], assignedUsers: ['Ragesoss'] });

    await act(async () => { mockWhoColorRequest.resolve(whoColorResponse); });
    expect(pending()).toEqual('pending');

    await act(async () => { mockUserIdsRequest.resolve(userIdsResponse); });
    expect(pending()).toEqual('settled');
    expect(html()).toContain('title="Ragesoss" class="editor-token token-editor-123');
  });

  test('does not wait for user ids in finder mode, where none are requested', async () => {
    await render({ users: null, showArticleFinder: true });

    await act(async () => { mockWhoColorRequest.resolve(whoColorResponse); });
    expect(pending()).toEqual('settled');
    expect(html()).toContain('token-editor-123');
  });

  test('does not credit text from longer user IDs that share a prefix', async () => {
    const prefixUsers = [{ username: 'StudentA' }, { username: 'StudentB' }];
    const mixedHtml = [
      '<span class="editor-token token-editor-123">exact</span>',
      '<span class="editor-token token-editor-123 extra-class">with-class</span>',
      '<span class="editor-token token-editor-1230">longer-a</span>',
      '<span class="editor-token token-editor-12345">longer-b</span>',
      '<span class="editor-token token-editor-4567">unrelated</span>'
    ].join(' ');

    await render({ users: prefixUsers });

    await act(async () => {
      mockWhoColorRequest.resolve({
        html: mixedHtml,
        tokens: [
          [0, 'exact', 1, 0, 0, '123', 0],
          [0, 'with-class', 1, 0, 0, '123', 0],
          [0, 'longer-a', 1, 0, 0, '1230', 0],
          [0, 'longer-b', 1, 0, 0, '12345', 0],
          [0, 'unrelated', 1, 0, 0, '4567', 0]
        ]
      });
    });
    await act(async () => {
      mockUserIdsRequest.resolve({
        query: {
          users: [
            { userid: 123, name: 'StudentA' },
            { userid: 456, name: 'StudentB' }
          ]
        }
      });
    });

    expect(pending()).toEqual('settled');
    expect(html()).toContain('<span title="StudentA" class="editor-token token-editor-123 user-highlight-1">exact</span>');
    expect(html()).toContain('<span title="StudentA" class="editor-token token-editor-123 user-highlight-1 extra-class"> with-class</span>');
    expect(html()).toContain('<span class="editor-token token-editor-1230"> longer-a</span>');
    expect(html()).toContain('<span class="editor-token token-editor-12345"> longer-b</span>');
    expect(html()).toContain('<span class="editor-token token-editor-4567"> unrelated</span>');
    expect(html()).not.toContain('title="StudentB"');

    const legendEntries = Array.from(container.querySelectorAll('#legend .article-viewer-legend'));
    const studentALegend = legendEntries.find(el => el.textContent.includes('StudentA'));
    const studentBLegend = legendEntries.find(el => el.textContent.includes('StudentB'));

    expect(studentALegend.className).toContain('user-legend-name');
    expect(studentALegend.querySelector('button.article-viewer-legend-button')).not.toBeNull();

    expect(studentBLegend.className).not.toContain('user-legend-name');
    expect(studentBLegend.querySelector('button.article-viewer-legend-button')).toBeNull();
    expect(studentBLegend.textContent).toContain(I18n.t('users.no_highlighting', { editor: 'StudentB' }));
  });
});
