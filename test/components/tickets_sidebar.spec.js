import '../testHelper';
import React from 'react';
import { Provider } from 'react-redux';
import configureMockStore from 'redux-mock-store';
import thunk from 'redux-thunk';

const { TextEncoder, TextDecoder } = require('util');

global.TextEncoder = global.TextEncoder || TextEncoder;
global.TextDecoder = global.TextDecoder || TextDecoder;
global.IS_REACT_ACT_ENVIRONMENT = true;

const { createRoot } = require('react-dom/client');
const { MemoryRouter } = require('react-router-dom');
const { act } = require('react-dom/test-utils');
const Sidebar = require('../../app/assets/javascripts/components/tickets/sidebar').default;

jest.mock('../../app/assets/javascripts/components/tickets/ticket_status_handler', () => () => null);
jest.mock('../../app/assets/javascripts/components/tickets/ticket_owner_handler', () => () => null);

describe('Ticket Sidebar', () => {
  let container;
  let root;

  const baseTicket = {
    id: 10,
    status: 0,
    owner: { id: 1, username: 'Admin' },
    sender: { username: 'StudentA', real_name: 'Student A' },
    messages: [{ id: 1 }]
  };

  const renderSidebar = async (project) => {
    const store = configureMockStore([thunk])({ admins: [] });
    container = document.createElement('div');
    document.body.appendChild(container);
    root = createRoot(container);

    await act(async () => {
      root.render(
        <Provider store={store}>
          <MemoryRouter>
            <Sidebar
              createdAt="2026-12-01T00:00:00Z"
              currentUser={{ id: 1 }}
              ticket={{ ...baseTicket, project }}
            />
          </MemoryRouter>
        </Provider>
      );
    });
  };

  afterEach(() => {
    if (root) {
      act(() => root.unmount());
      root = null;
    }
    if (container) {
      container.remove();
      container = null;
    }
  });

  it('renders course and related-tickets links when ticket.project has an id', async () => {
    await renderSidebar({
      id: 5,
      slug: 'School/Course_(2026)',
      title: 'Course (2026)'
    });

    const courseLink = container.querySelector('.course-name a');
    const relatedLink = container.querySelector('.related-tickets a');

    expect(courseLink).not.toBeNull();
    expect(courseLink.getAttribute('href')).toBe('/courses/School/Course_(2026)');
    expect(courseLink.textContent).toBe('Course page: Course (2026)');

    expect(relatedLink).not.toBeNull();
    expect(relatedLink.getAttribute('href')).toBe('/tickets/dashboard?search_by_course=School/Course_(2026)');
    expect(relatedLink.textContent).toBe('Search all tickets for: Course (2026)');
  });

  it.each([
    [{ id: null, slug: null, title: null }],
    [{}]
  ])('hides the related-tickets link when ticket.project has no id (%o)', async (project) => {
    await renderSidebar(project);

    expect(container.querySelector('.course-name').textContent).toBe('Course Unknown');
    expect(container.querySelector('.related-tickets')).toBeNull();
    expect(container.querySelector('a[href*="search_by_course"]')).toBeNull();
  });
});
