import React from 'react';
import List from '../common/list.jsx';
import Row from './tickets_table_row';

// A table of open tickets that need attention first, shown above the rest.
// When the current filters hide every one of them, a note says so, with a
// button to switch to the filters that show them all.
const HighlightedTickets = ({
  className, heading, hiddenNote, tickets, hiddenCount, keys, sortBy, showAll
}) => {
  let content;
  if (tickets.length) {
    content = (
      <List
        className="table--expandable table--hoverable"
        elements={tickets.map(ticket => <Row key={ticket.id} ticket={ticket} />)}
        keys={keys}
        sortBy={sortBy}
        sortable={true}
        table_key="tickets"
      />
    );
  } else {
    content = (
      <p className="highlighted-tickets__hidden">
        <span>{hiddenNote(hiddenCount)}</span>
        <button type="button" className="button small" onClick={showAll}>
          Show all
        </button>
      </p>
    );
  }

  return (
    <section className={`highlighted-tickets ${className}`}>
      <h2>{heading}</h2>
      {content}
    </section>
  );
};

export default HighlightedTickets;
