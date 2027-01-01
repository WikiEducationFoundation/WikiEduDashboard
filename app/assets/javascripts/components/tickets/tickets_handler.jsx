import React, { useEffect, useState } from 'react';
import { useDispatch, useSelector } from 'react-redux';

import Row from './tickets_table_row';
import Pagination from './pagination';
import Loading from '../common/loading';
import List from '../common/list.jsx';
import TicketOwnersFilter from './ticket_owners_filter';
import TicketStatusesFilter from './ticket_statuses_filter';
import HighlightedTickets from './highlighted_tickets';
import { isOpenNeedHelpTicket, isOpenPriorityTicket } from './util';
import { fetchTickets, sortTickets, setInitialTicketFilters, showAllOpenTickets } from '../../actions/tickets_actions';
import { getFilteredTickets, getOpenNeedHelpTickets, getOpenPriorityTickets } from '../../selectors';

const EMPTY_SEARCH_QUERY = {
  by_email_or_username: '',
  in_subject: '',
  in_content: '',
  by_course: ''
};

const getCourseSearchParamInURL = () => {
  const urlParams = new URLSearchParams(window.location.search);
  return urlParams.get('search_by_course');
};

const TicketsHandler = () => {
  const [page, setPage] = useState(0);
  const [mode, setMode] = useState('filter');
  const [searchQuery, setSearchQuery] = useState(EMPTY_SEARCH_QUERY);

  const dispatch = useDispatch();
  const tickets = useSelector(state => state.tickets);
  const filteredTickets = useSelector(state => getFilteredTickets(state));
  const openNeedHelpTickets = useSelector(state => getOpenNeedHelpTickets(state));
  const openPriorityTickets = useSelector(state => getOpenPriorityTickets(state));

  const runSearch = (query) => {
    setPage(0);
    setMode('search');
    dispatch(fetchTickets(query));
  };

  useEffect(() => {
    const searchByCourseParamInURL = getCourseSearchParamInURL();

    if (searchByCourseParamInURL) {
      const initialSearchQuery = { ...EMPTY_SEARCH_QUERY, by_course: searchByCourseParamInURL };
      setSearchQuery(initialSearchQuery);
      dispatch(setInitialTicketFilters());
      runSearch(initialSearchQuery);
    } else if (!tickets.all.length || tickets.isSearchResult) {
      dispatch(fetchTickets());
      dispatch(setInitialTicketFilters());
    }
  }, []);

  const updateSearchQuery = (e, queryKey) => {
    setSearchQuery(prevState => ({ ...prevState, [queryKey]: e.target.value }));
  };

  const doSearch = () => {
    runSearch(searchQuery);
  };

  const clearSearch = () => {
    setPage(0);
    setMode('filter');
    setSearchQuery(EMPTY_SEARCH_QUERY);
    dispatch(fetchTickets());
  };

  const getTickets = () => {
    if (mode === 'filter') {
      return filteredTickets;
    }

    return tickets.all;
  };

  const goToPage = (newPage) => {
    setPage(newPage);
  };

  const showAllHighlightedTickets = () => {
    setPage(0);
    dispatch(showAllOpenTickets());
  };

  const keys = {
    sender: {
      label: 'Sender',
      desktop_only: false,
      sortable: true
    },
    subject: {
      label: 'Subject',
      desktop_only: false,
      sortable: true
    },
    course_title: {
      label: 'Course',
      desktop_only: false,
      sortable: true
    },
    created_at: {
      label: 'Created',
      desktop_only: false,
      sortable: true
    },
    status: {
      label: 'Status',
      desktop_only: false,
      sortable: true
    },
    owner: {
      label: 'Ticket Owner',
      desktop_only: true,
      sortable: true
    },
    actions: {
      label: 'Actions',
      desktop_only: false,
      sortable: false
    }
  };
  const TICKETS_PER_PAGE = 10;

  const isEmptySearch = Object.values(searchQuery).every(val => val === '');

  const listedTickets = getTickets();
  const needHelpTickets = listedTickets.filter(isOpenNeedHelpTicket);
  const priorityTickets = listedTickets.filter(isOpenPriorityTicket);
  const otherTickets = listedTickets.filter(ticket => (
    !isOpenNeedHelpTicket(ticket) && !isOpenPriorityTicket(ticket)
  ));
  // Search results are not filtered, so each highlighted table shows only when
  // the results include one of its tickets. Otherwise, it shows whenever any
  // of its tickets are open.
  const showHighlighted = (listed, open) => (
    mode === 'search' ? listed.length > 0 : open.length > 0
  );
  const showNeedHelpTickets = showHighlighted(needHelpTickets, openNeedHelpTickets);
  const showPriorityTickets = showHighlighted(priorityTickets, openPriorityTickets);
  const sortBy = key => dispatch(sortTickets(key));

  const pagesLength = Math.floor((otherTickets.length - 1) / TICKETS_PER_PAGE) + 1;
  const elements = otherTickets
    .slice(page * TICKETS_PER_PAGE, page * TICKETS_PER_PAGE + TICKETS_PER_PAGE)
    .map(ticket => <Row key={ticket.id} ticket={ticket} />);

  // Since this is used multiple places (student_list.jsx), we should
  // refactor this a bit.
  if (tickets.sort.key && keys[tickets.sort.key]) {
    const order = (tickets.sort.sortKey) ? 'asc' : 'desc';
    keys[tickets.sort.key].order = order;
  }

  return (
    <section className="container ticket-dashboard">
      <h1 className="mt4">Ticketing Dashboard</h1>
      <div>
        <div>
          <span className="pull-left w10">Status: </span>
          <TicketStatusesFilter disabled={mode === 'search'} />
          <span className="pull-left w10">Owner: </span>
          <TicketOwnersFilter disabled={mode === 'search'} />
        </div>
        <div style={{
          display: 'grid',
          gridTemplateColumns: '1fr 1fr',
          gap: '5px',
          marginTop: '5px'
        }}
        >
          <input
            type="text"
            name="tickets_search_email_or_username"
            value={searchQuery.by_email_or_username}
            onChange={e => updateSearchQuery(e, 'by_email_or_username')}
            placeholder="Search by email or username"
          />
          <input
            type="text"
            name="tickets_search_subject"
            value={searchQuery.in_subject}
            onChange={e => updateSearchQuery(e, 'in_subject')}
            placeholder="Search by subject"
          />
          <input
            type="text"
            name="tickets_search_content"
            value={searchQuery.in_content}
            onChange={e => updateSearchQuery(e, 'in_content')}
            placeholder="Search by content"
          />
          <input
            type="text"
            name="tickets_search_course"
            value={searchQuery.by_course}
            onChange={e => updateSearchQuery(e, 'by_course')}
            placeholder="Search by course"
          />
        </div>
        <div style={{ display: 'flex', justifyContent: 'flex-end', marginTop: 10 }}>
          <button
            type="button"
            onClick={doSearch}
            className="button dark"
            name="search_tickets"
            disabled={isEmptySearch}
          >
            {I18n.t('tickets.search_bar_placeholder')}
          </button>
          <button
            type="button"
            onClick={clearSearch}
            className="button"
            name="clear_search"
          >
            Clear search
          </button>
        </div>
      </div>
      <hr />
      {
        tickets.loading
          ? <Loading />
          : (
            <>
              {showNeedHelpTickets && (
                <HighlightedTickets
                  className="need-help-tickets"
                  heading="Need Help Alerts"
                  hiddenNote={() => 'No open Need Help alerts match current filters.'}
                  tickets={needHelpTickets}
                  hiddenCount={openNeedHelpTickets.length}
                  keys={keys}
                  sortBy={sortBy}
                  showAll={showAllHighlightedTickets}
                />
              )}
              {showPriorityTickets && (
                <HighlightedTickets
                  className="priority-tickets"
                  heading="Priority alerts"
                  hiddenNote={count => `None of the ${count} open priority alerts match current filters.`}
                  tickets={priorityTickets}
                  hiddenCount={openPriorityTickets.length}
                  keys={keys}
                  sortBy={sortBy}
                  showAll={showAllHighlightedTickets}
                />
              )}
              {(showNeedHelpTickets || showPriorityTickets) && (
                <hr className="highlighted-tickets__divider" />
              )}
              <List
                className="table--expandable table--hoverable"
                elements={elements}
                keys={keys}
                sortBy={sortBy}
                sortable={true}
                table_key="tickets"
              />
              <Pagination
                currentPage={page}
                goToPage={goToPage}
                length={pagesLength}
              />
            </>
          )
      }
    </section>
  );
};

export default (TicketsHandler);
