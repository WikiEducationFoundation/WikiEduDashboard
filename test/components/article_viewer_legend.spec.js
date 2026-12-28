import '../testHelper';

const { TextEncoder, TextDecoder } = require('util');
global.TextEncoder = global.TextEncoder || TextEncoder;
global.TextDecoder = global.TextDecoder || TextDecoder;
global.IS_REACT_ACT_ENVIRONMENT = true;

// Ensure translations exist in test environment
if (typeof I18n !== 'undefined') {
  I18n.translations = I18n.translations || {};
  I18n.translations.en = I18n.translations.en || {};
  I18n.translations.en.users = I18n.translations.en.users || {};
  I18n.translations.en.users.scroll_to_users_edits = 'Scroll to Next Edit by %{username}';
}

const React = require('react');
const { createRoot } = require('react-dom/client');
const { act } = require('react-dom/test-utils');
const { Provider } = require('react-redux');
const { createStore, applyMiddleware } = require('redux');
const thunk = require('redux-thunk').default;
const Scroll = require('react-scroll');
const reducer = require('../../app/assets/javascripts/reducers').default;
const ArticleViewerLegend = require('../../app/assets/javascripts/components/common/ArticleViewer/authorship/ArticleViewerLegend').default;
const ArticleScroll = require('../../app/assets/javascripts/components/common/ArticleViewer/authorship/ArticleScroll').default;

const article = {
  language: 'en',
  project: 'wikipedia',
  title: 'Test Article'
};

const mockUsers = [
  {
    name: 'TestEditor1',
    userid: 1
  },
  {
    name: 'TestEditor2',
    userid: 2
  }
];

let container;
let root;

const renderComponent = (props = {}) => {
  const store = createStore(reducer, applyMiddleware(thunk));

  const defaultProps = {
    article,
    users: mockUsers,
    colors: ['user-highlight-1', 'user-highlight-2'],
    status: 'ready',
    failureMessage: null,
    contributingEditorIds: new Set(['1'])
  };

  act(() => {
    root.render(
      React.createElement(Provider, { store },
        React.createElement(ArticleViewerLegend, { ...defaultProps, ...props }))
    );
  });
};

describe('ArticleViewerLegend', () => {
  let scrollBox;
  let run;

  beforeEach(() => {
    container = document.createElement('div');
    document.body.appendChild(container);
    root = createRoot(container);
    scrollBox = document.createElement('div');
    scrollBox.id = 'article-scrollbox-id';
    scrollBox.innerHTML = `
      <p>
        <span class="authorship-run" data-editor="TestEditor1">
          <span class="editor-token token-editor-1" id="token-1">text</span>
        </span>
      </p>`;
    document.body.appendChild(scrollBox);
    run = scrollBox.querySelector('.authorship-run');
    // JSDOM does not lay out elements. Only this run has a visible box.
    run.getClientRects = () => [run.getBoundingClientRect()];
    jest.spyOn(Scroll.scroller, 'scrollTo').mockImplementation(() => {});
    jest.spyOn(Scroll.animateScroll, 'scrollMore').mockImplementation(() => {});
  });

  afterEach(() => {
    act(() => root.unmount());
    container.remove();
    scrollBox.remove();
    jest.restoreAllMocks();
  });

  test('renders a button with a localized aria-label for a visible edit', () => {
    renderComponent();
    const button = container.querySelector('.article-viewer-legend-button');
    expect(button).not.toBeNull();
    expect(button.getAttribute('aria-label')).toBe('Scroll to Next Edit by TestEditor1');
  });

  test('renders user talk page link on username text', () => {
    renderComponent();
    const link = container.querySelector('a[href^="https://en.wikipedia.org/wiki/User_talk:"]');
    expect(link).not.toBeNull();
    expect(link.textContent).toBe('TestEditor1');
  });

  test('scopes user-legend-name to editors with visible highlights', () => {
    renderComponent();
    const legendNodes = container.querySelectorAll('.article-viewer-legend');

    // First user is active editor -> should have user-legend-name
    const activeLegend = Array.from(legendNodes).find(node => node.textContent.includes('TestEditor1'));
    expect(activeLegend.classList.contains('user-legend-name')).toBe(true);

    // Second user is inactive editor -> should NOT have user-legend-name
    const inactiveLegend = Array.from(legendNodes).find(node => node.textContent.includes('TestEditor2'));
    expect(inactiveLegend.classList.contains('user-legend-name')).toBe(false);
  });

  test('handles empty users array safely without crashing', () => {
    expect(() => {
      renderComponent({ users: [] });
      expect(container.innerHTML).toContain('Edits by');
    }).not.toThrow();
  });

  test('scrolls and focuses the first visible run, skipping a hidden edit in the same paragraph', () => {
    const hidden = run.cloneNode(true);
    hidden.querySelector('.editor-token').id = 'token-0';
    run.before(hidden);
    run.focus = jest.fn();
    renderComponent();
    act(() => container.querySelector('.article-viewer-legend-button').click());

    expect(Scroll.scroller.scrollTo).toHaveBeenCalledWith('token-1', expect.anything());
    expect(run.focus).toHaveBeenCalledWith({ preventScroll: true });
  });

  test('distinguishes a hidden contribution from an absent one', () => {
    run.style.visibility = 'hidden';
    renderComponent();
    expect(container.querySelector('.article-viewer-legend-button')).toBeNull();
    expect(container.querySelector('.user-legend-name')).toBeNull();
    expect(container.textContent).toContain(I18n.t('users.contributions_not_highlighted', { username: 'TestEditor1' }));
    expect(container.textContent).toContain(I18n.t('users.no_highlighting', { editor: 'TestEditor2' }));
  });

  test('scrolling with no matching run is a no-op', () => {
    const scroller = new ArticleScroll(scrollBox);
    expect(scroller.scrollTo('TestEditor2', scrollBox)).toBeUndefined();
    expect(Scroll.scroller.scrollTo).not.toHaveBeenCalled();
  });

  test('visits a paragraph once before moving to a standalone highlight without a token ID', () => {
    const second = run.cloneNode(true);
    second.getClientRects = run.getClientRects;
    second.querySelector('.editor-token').id = 'token-2';
    run.after(second);
    const standalone = run.cloneNode(true);
    standalone.getClientRects = run.getClientRects;
    standalone.querySelector('.editor-token').removeAttribute('id');
    standalone.scrollIntoView = jest.fn();
    scrollBox.appendChild(standalone);

    const scroller = new ArticleScroll(scrollBox);
    expect(scroller.scrollTo('TestEditor1', scrollBox)).toBe(run);
    expect(scroller.scrollTo('TestEditor1', scrollBox)).toBe(standalone);
    expect(standalone.scrollIntoView).toHaveBeenCalledWith({ block: 'nearest' });
  });
});
