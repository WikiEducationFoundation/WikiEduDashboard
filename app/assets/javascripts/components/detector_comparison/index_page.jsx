/* eslint-disable i18next/no-literal-string */
// English-only research page: no i18n, by decision (see descriptions.js).
import React, { useEffect, useState } from 'react';
import PropTypes from 'prop-types';
import { Link, useLocation, useNavigate, useParams } from 'react-router-dom';
import { DATASETS, DETECTORS, INDEX_AUTHORSHIP_NOTE } from './descriptions';
import { BAR_DETECTORS, datasetPath, editionPath, fetchIndex } from './data';
import { SELECTION_KEYS, selectionParams } from './selection';
import CuratedViews from './curated_views';
import AuthorshipNote, { AuthorshipDagger, CreditsDagger } from './authorship_note';

// Every edition of the conclusions, newest first, with the one shown marked.
const Editions = ({ editions, current }) => {
  if (editions.length < 2) return null;
  return (
    <section className="detector-comparison__editions">
      <h2>Editions</h2>
      <ul>
        {editions.map((edition, index) => (
          <li key={edition.key}>
            {edition.key === current
              ? <strong aria-current="page">{edition.label}</strong>
              : <Link to={editionPath(index === 0 ? null : edition.key)}>{edition.label}</Link>}
          </li>
        ))}
      </ul>
    </section>
  );
};

Editions.propTypes = {
  editions: PropTypes.arrayOf(PropTypes.shape({ key: PropTypes.string, label: PropTypes.string })).isRequired,
  current: PropTypes.string,
};

// Every detector on the page: its name opens the 16-topic table showing only that detector, in
// its bar color, and its website follows.
const DetectorList = () => (
  <section className="detector-comparison__detector-list">
    <h2>Detectors</h2>
    <ul>
      {BAR_DETECTORS.map(({ key, id, color }) => {
        const { label, url } = DETECTORS[key];
        return (
          <li key={id}>
            <svg width="10" height="10" aria-hidden="true"><rect width="10" height="10" rx="2" fill={color} /></svg>
            <Link to={`${datasetPath('topics')}?${selectionParams({ detectors: [id] })}`}>{label}</Link>
            {' '}
            <a className="detector-comparison__detector-site" href={url}>{new URL(url).hostname.replace(/^www\./, '')}</a>
          </li>
        );
      })}
    </ul>
  </section>
);

// The index: the operator's preamble and conclusions (the newest edition, or an earlier one at
// /detector_comparison/editions/YYYY-MM), then a way into each dataset.
const IndexPage = () => {
  const [data, setData] = useState(null);
  const [failed, setFailed] = useState(false);
  const { hash, search } = useLocation();
  const navigate = useNavigate();
  const { edition } = useParams();

  // A table selection in the address comes from a link made before the 16-topic table had a
  // page of its own; send it there.
  const legacySelection = SELECTION_KEYS.some(key => new URLSearchParams(search).has(key));
  useEffect(() => {
    if (legacySelection) navigate(`${datasetPath('topics')}${search}${hash}`, { replace: true });
  }, [legacySelection]);

  useEffect(() => {
    setData(null);
    fetchIndex(edition).then(setData).catch(() => setFailed(true));
  }, [edition]);
  // Links such as "All conclusions" name a section: scroll to it once the page has rendered.
  useEffect(() => {
    if (data && hash) document.getElementById(decodeURIComponent(hash.slice(1)))?.scrollIntoView();
  }, [data, hash]);

  if (failed) return <div className="container detector-comparison"><p>The comparison data could not be loaded.</p></div>;
  if (!data || legacySelection) return <div className="container detector-comparison"><p>Loading…</p></div>;

  const intro = data.intro || { preamble_html: '', views: [], editions: [] };
  const earlier = intro.latest === false;
  const label = intro.editions?.find(item => item.key === intro.edition)?.label;
  return (
    <div className="container detector-comparison">
      <h1>AI detector comparison<CreditsDagger /></h1>
      {earlier && (
        <p className="detector-comparison__edition-notice">
          <strong>{label} conclusions</strong> <Link to={editionPath(null)}>Latest edition</Link>
        </p>
      )}
      {/* Operator-written Markdown rendered with HTML escaped (RenderDetectorComparisonIntro). */}
      <div className="detector-comparison__preamble" dangerouslySetInnerHTML={{ __html: intro.preamble_html }} />
      <DetectorList />
      <CuratedViews views={intro.views} edition={earlier ? intro.edition : undefined} />
      <Editions editions={intro.editions || []} current={intro.edition} />

      <section className="detector-comparison__datasets">
        <h2>Datasets<AuthorshipDagger /></h2>
        <ul className="detector-comparison__dataset-cards">
          {DATASETS.map(dataset => (
            <li key={dataset.key} className="detector-comparison__dataset-card">
              <h3><Link to={datasetPath(dataset.key)}>{dataset.title}</Link></h3>
              <p>{dataset.description}</p>
              {data.counts?.[dataset.key] !== undefined && (
                <p className="detector-comparison__help">{data.counts[dataset.key].toLocaleString()} texts</p>
              )}
            </li>
          ))}
        </ul>
      </section>

      <AuthorshipNote note={INDEX_AUTHORSHIP_NOTE} />
    </div>
  );
};

export default IndexPage;
