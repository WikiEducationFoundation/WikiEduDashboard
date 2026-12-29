import '../testHelper';
import React from 'react';
import { createRoot } from 'react-dom/client';
import { Provider } from 'react-redux';
import configureMockStore from 'redux-mock-store';
import thunk from 'redux-thunk';
import { act } from 'react-dom/test-utils';
import TicketsHandler from '../../app/assets/javascripts/components/tickets/tickets_handler';
import {
  fetchTickets,
  setInitialTicketFilters
} from '../../app/assets/javascripts/actions/tickets_actions';

global.IS_REACT_ACT_ENVIRONMENT = true;

jest.mock('../../app/assets/javascripts/actions/tickets_actions', () => ({
  fetchTickets: jest.fn(() => ({ type: 'MOCK_FETCH_TICKETS' })),
  sortTickets: jest.fn(() => ({ type: 'MOCK_SORT_TICKETS' })),
  setInitialTicketFilters: jest.fn(() => ({ type: 'MOCK_SET_INITIAL_FILTERS' })),
  showAllOpenTickets: jest.fn(() => ({ type: 'MOCK_SHOW_ALL_OPEN' }))
}));
jest.mock('../../app/assets/javascripts/components/tickets/tickets_table_row', () => () => null);
jest.mock('../../app/assets/javascripts/components/tickets/pagination', () => () => null);
jest.mock('../../app/assets/javascripts/components/common/loading', () => () => null);
jest.mock('../../app/assets/javascripts/components/tickets/highlighted_tickets', () => () => null);
jest.mock('../../app/assets/javascripts/components/tickets/ticket_owners_filter', () => (
  ({ disabled }) => <div data-testid="owners-filter" data-disabled={String(disabled)} />
));
jest.mock('../../app/assets/javascripts/components/tickets/ticket_statuses_filter', () => (
  ({ disabled }) => <div data-testid="statuses-filter" data-disabled={String(disabled)} />
));
jest.mock('../../app/assets/javascripts/components/common/list.jsx', () => (
  ({ elements }) => <div data-testid="tickets-list" data-count={String(elements.length)} />
));

const buildStore = (overrides = {}) => configureMockStore([thunk])({
  tickets: {
    all: [],
    selected: {},
    filters: {
      owners: [{ label: 'Admin', value: 1 }],
      statuses: [{ label: 'Open', value: 0 }],
      search: ''
    },
    loading: false,
    isSearchResult: false,
    sort: { sortKey: null, key: null },
    ...overrides
  }
});

describe('TicketsHandler', () => {
  let container;
  let root;

  const renderWithUrl = async (url, ticketOverrides = {}) => {
    window.history.replaceState(null, '', url);
    const store = buildStore(ticketOverrides);
    container = document.createElement('div');
    document.body.appendChild(container);
    root = createRoot(container);
    await act(async () => {
      root.render(
        <Provider store={store}>
          <TicketsHandler />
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
    jest.clearAllMocks();
  });

  it('fetches course tickets in search mode when search_by_course is in the URL', async () => {
    const resolvedOtherOwnerTicket = {
      id: 42,
      status: 1,
      owner: { id: 99 },
      messages: [],
      project: { slug: 'School/Course_(2026)' }
    };

    await renderWithUrl('/tickets/dashboard?search_by_course=School%2FCourse_(2026)', {
      all: [resolvedOtherOwnerTicket]
    });

    expect(fetchTickets).toHaveBeenCalledWith({
      by_email_or_username: '',
      in_subject: '',
      in_content: '',
      by_course: 'School/Course_(2026)'
    });
    expect(setInitialTicketFilters).toHaveBeenCalledTimes(1);
    expect(container.querySelector('input[name="tickets_search_course"]').value).toBe('School/Course_(2026)');
    expect(container.querySelector('[data-testid="statuses-filter"]').dataset.disabled).toBe('true');
    expect(container.querySelector('[data-testid="owners-filter"]').dataset.disabled).toBe('true');
    expect(container.querySelector('[data-testid="tickets-list"]').dataset.count).toBe('1');
  });

  it('fetches default tickets in filter mode when no search_by_course param is present', async () => {
    await renderWithUrl('/tickets/dashboard');

    expect(fetchTickets).toHaveBeenCalledWith();
    expect(setInitialTicketFilters).toHaveBeenCalledTimes(1);
    expect(container.querySelector('[data-testid="statuses-filter"]').dataset.disabled).toBe('false');
    expect(container.querySelector('[data-testid="owners-filter"]').dataset.disabled).toBe('false');
  });

  it('reloads default tickets on dashboard mount when cached tickets came from a search', async () => {
    await renderWithUrl('/tickets/dashboard', {
      all: [{ id: 42, status: 0, owner: { id: 1 }, messages: [] }],
      isSearchResult: true
    });

    expect(fetchTickets).toHaveBeenCalledWith();
    expect(setInitialTicketFilters).toHaveBeenCalledTimes(1);
  });

  it('keeps cached default queue on dashboard mount when not from a search', async () => {
    await renderWithUrl('/tickets/dashboard', {
      all: [{ id: 42, status: 0, owner: { id: 1 }, messages: [] }],
      isSearchResult: false
    });

    expect(fetchTickets).not.toHaveBeenCalled();
  });
});
