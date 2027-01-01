import '../testHelper';

const React = require('react');
const { Provider } = require('react-redux');
const { createRoot } = require('react-dom/client');
const { act } = require('react-dom/test-utils');
global.IS_REACT_ACT_ENVIRONMENT = true;
const Alert = require('../../app/assets/javascripts/components/alerts/alert').default;

describe('Alert row', () => {
  const renderRow = (alert, adminAlert = true) => {
    const container = document.createElement('tbody');
    const root = createRoot(container);
    act(() => root.render(
      React.createElement(Provider, { store: reduxStore },
        React.createElement(Alert, { alert, adminAlert }))
    ));
    const markup = container.innerHTML;
    act(() => root.unmount());
    return markup;
  };

  const alert = {
    id: 4, type: 'PreexistingAiTextAlert', created_at: '2026-10-01T12:00:00Z',
    details: { preexisting_text: {
      source: 'same_page', windows: [{ coverage: 0.95 }, { coverage: null }]
    } }
  };

  test('shows the source and coverage in order for admins', () => {
    const row = renderRow(alert);
    expect(row).toContain('Same page');
    expect(row).toContain('95%, —');
    expect(row).toContain('/alerts_list/4');
  });

  test('omits evidence outside the admin list', () => {
    expect(renderRow(alert, false)).not.toContain('Same page');
  });

  test('still renders an older alert without evidence', () => {
    expect(renderRow({ ...alert, type: 'AiEditAlert', details: {} })).toContain('AiEditAlert');
  });
});
