/* eslint-disable i18next/no-literal-string */
// English-only research page: no i18n, by decision (see descriptions.js).
import React from 'react';
import PropTypes from 'prop-types';
import { Link, useLocation, useNavigate, useSearchParams } from 'react-router-dom';
import { selectionParams, showsSelection } from './selection';
import { datasetPath, EDITION_PARAM, editionPath, INDEX_PATH } from './data';

export const TABLE_ID = 'detector-comparison-table';
export const LIST_ID = 'detector-comparison-conclusions';
const CUES = {
  topics: 'Show in the 16-topic table →',
  known_human: 'Show in the known-human table →',
  short_texts: 'Show in the short-text tables →',
};

// A dataset's page showing a selection, naming the edition it belongs to unless it is the newest.
const selectionPath = (dataset, selection, edition) => {
  const params = selectionParams(selection);
  if (edition) params.set(EDITION_PARAM, edition);
  return `${datasetPath(dataset)}?${params}`;
};

const viewPath = (view, edition) => selectionPath(view.dataset, view.selection, edition);

// A view's description links to its options as option:name (RenderDetectorComparisonIntro checks
// that each names one); each becomes a link to the option's table. The option being shown is
// marked as the current one.
const OPTION_LINK = /href="option:([^"]*)"/g;
const withOptionLinks = (html, view, edition, activeOption) => html.replace(OPTION_LINK, (link, name) => {
  const option = view?.options?.[name];
  if (!option) return link;
  const path = selectionPath(option.dataset, option.selection, edition).replaceAll('&', '&amp;');
  return `href="${path}"${name === activeOption ? ' aria-current="true"' : ''}`;
});

// Operator-written Markdown, rendered with HTML escaped (RenderDetectorComparisonIntro). Its
// links to these pages go through the router, and a link to a section of the page being shown
// keeps the table's selection, so following one doesn't reset the view the text describes.
const Gloss = ({ view, edition, activeOption }) => {
  const navigate = useNavigate();
  const { pathname, search } = useLocation();
  const onClick = (event) => {
    const link = event.target.closest('a');
    if (!link || link.origin !== window.location.origin || !link.pathname.startsWith(INDEX_PATH)) return;
    if (event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
    event.preventDefault();
    if (link.pathname === pathname && !link.search) {
      navigate(`${pathname}${search}${link.hash}`);
      document.getElementById(decodeURIComponent(link.hash.slice(1)))?.scrollIntoView();
    } else {
      navigate(`${link.pathname}${link.search}${link.hash}`);
    }
  };
  const html = withOptionLinks(view.description_html, view, edition, activeOption);
  // The clicks handled here are on the links inside, which the keyboard activates with a click.
  // eslint-disable-next-line jsx-a11y/click-events-have-key-events, jsx-a11y/no-static-element-interactions
  return <div className="detector-comparison__view-description" onClick={onClick} dangerouslySetInnerHTML={{ __html: html }} />;
};
Gloss.propTypes = { view: PropTypes.object.isRequired, edition: PropTypes.string, activeOption: PropTypes.string };

// The operator's conclusions on the index: each card opens its dataset's table with a saved
// selection. The whole card is clickable; the title is the link for keyboard and screen-reader
// use, and links in the gloss, such as those to the view's options, work as links.
const CuratedViews = ({ views, edition }) => {
  const navigate = useNavigate();
  if (!views.length) return null;

  const onCardClick = (event, view) => {
    if (event.target.closest('a')) return;
    navigate(viewPath(view, edition));
  };

  return (
    <ol className="detector-comparison__views" id={LIST_ID}>
      {views.map(view => (
        // The card is a larger click target for the title link, which keyboard users reach.
        // eslint-disable-next-line jsx-a11y/click-events-have-key-events, jsx-a11y/no-noninteractive-element-interactions
        <li key={view.key} onClick={event => onCardClick(event, view)} className="detector-comparison__view">
          <h3 className="detector-comparison__view-heading">
            <Link className="detector-comparison__view-button" to={viewPath(view, edition)}>{view.title}</Link>
          </h3>
          <Gloss view={view} edition={edition} />
          <p className="detector-comparison__view-cue" aria-hidden="true">{CUES[view.dataset] || CUES.topics}</p>
        </li>
      ))}
    </ol>
  );
};

CuratedViews.propTypes = { views: PropTypes.array.isRequired, edition: PropTypes.string };

// The view the address shows, and which of its options. An option can be the view's own
// selection too, so it is looked for first, to mark its link as the one shown.
const shownView = (views, dataset, params) => {
  const shows = target => target.dataset === dataset && showsSelection(params, target.selection);
  for (const view of views) {
    const option = Object.keys(view.options || {}).find(name => shows(view.options[name]));
    if (option || shows(view)) return { view, option };
  }
  return null;
};

// The conclusion a dataset's table is showing, above the table so its text sits next to the data.
export const ActiveView = ({ views, dataset }) => {
  const [params] = useSearchParams();
  const shown = shownView(views, dataset, params);
  if (!shown) return null;
  const edition = params.get(EDITION_PARAM) || undefined;
  return (
    <section className="detector-comparison__active-view" aria-live="polite">
      <p className="detector-comparison__view-cue">Showing</p>
      <h2 className="detector-comparison__view-heading">{shown.view.title}</h2>
      <Gloss view={shown.view} edition={edition} activeOption={shown.option} />
      <p><Link to={`${editionPath(edition)}#${LIST_ID}`}>All conclusions</Link></p>
    </section>
  );
};

ActiveView.propTypes = { views: PropTypes.array.isRequired, dataset: PropTypes.string.isRequired };

export default CuratedViews;
