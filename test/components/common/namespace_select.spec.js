import '../../testHelper';

const React = require('react');
const { createRoot } = require('react-dom/client');
const { act } = require('react-dom/test-utils');
const NamespaceSelect = require('../../../app/assets/javascripts/components/common/namespace_select').default;

global.IS_REACT_ACT_ENVIRONMENT = true;

describe('NamespaceSelect', () => {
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

  test('read-only view lists namespaces for wikis whose language code contains a hyphen', () => {
    const wikis = [
      { language: 'en', project: 'wikipedia' },
      { language: 'cbk-zam', project: 'wikipedia' }
    ];
    const namespaces = ['cbk-zam.wikipedia.org-namespace-2'];
    act(() => {
      root.render(<NamespaceSelect wikis={wikis} namespaces={namespaces} readOnly onChange={() => {}} />);
    });
    expect(container.textContent).toContain('en.wikipedia.org - Mainspace');
    expect(container.textContent).toContain('cbk-zam.wikipedia.org - Userspace');
    expect(container.textContent).not.toContain('cbk-zam.wikipedia.org - Mainspace');
  });

  test('editable view keeps the tracked namespaces of wikis whose language code contains a hyphen', () => {
    const wikis = [{ language: 'cbk-zam', project: 'wikipedia' }];
    const namespaces = ['cbk-zam.wikipedia.org-namespace-2'];
    const onChange = jest.fn();
    act(() => {
      root.render(<NamespaceSelect wikis={wikis} namespaces={namespaces} onChange={onChange} />);
    });
    expect(onChange).toHaveBeenCalledWith(['cbk-zam.wikipedia.org-namespace-2']);
    expect(onChange).not.toHaveBeenCalledWith([]);
  });
});
