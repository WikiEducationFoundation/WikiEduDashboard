import '../../testHelper';

const React = require('react');
const { createRoot } = require('react-dom/client');
const { act } = require('react-dom/test-utils');

jest.mock('../../../app/assets/javascripts/components/common/OverviewStats/overview_stats_content', () => () => null);
const OverviewStatsTabs = require('../../../app/assets/javascripts/components/common/overview_stats_tabs').default;

global.IS_REACT_ACT_ENVIRONMENT = true;

describe('OverviewStatsTabs', () => {
  let container;
  let root;

  beforeEach(() => {
    container = document.createElement('div');
    document.body.appendChild(container);
    root = createRoot(container);
  });

  afterEach(() => {
    act(() => root.unmount());
    container.remove();
  });

  test('titles stats tabs for wikis whose language code contains a hyphen', () => {
    const course = { wikis: [{ language: 'en', project: 'wikipedia' }, { language: 'cbk-zam', project: 'wikipedia' }] };
    const statistics = {
      'en.wikipedia.org-namespace-0': { edited_count: '1' },
      'cbk-zam.wikipedia.org-namespace-2': { edited_count: '1' }
    };
    act(() => {
      root.render(<OverviewStatsTabs course={course} statistics={statistics} />);
    });
    const titles = Array.from(container.querySelectorAll('[role="tab"]')).map(tab => tab.textContent);
    expect(titles).toStrictEqual(['cbk-zam.wikipedia.org - Userspace', 'en.wikipedia.org - Mainspace']);
  });
});
