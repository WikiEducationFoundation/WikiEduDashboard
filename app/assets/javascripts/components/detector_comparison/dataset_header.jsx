/* eslint-disable i18next/no-literal-string */
// English-only research page: no i18n, by decision (see descriptions.js).
import React, { useEffect } from 'react';
import PropTypes from 'prop-types';
import { Link, useLocation, useSearchParams } from 'react-router-dom';
import { DATASETS } from './descriptions';
import { datasetPath, EDITION_PARAM, editionPath } from './data';
import { CreditsDagger } from './authorship_note';

// The top of a dataset's page: the way back to the index (or to the earlier edition whose
// conclusion opened it), a switch to the other dataset, and the dataset's title. Arriving from another page starts at the top, unless the address names
// a section to scroll to.
const DatasetHeader = ({ current }) => {
  const { hash } = useLocation();
  useEffect(() => {
    if (!hash) window.scrollTo({ top: 0, behavior: 'instant' });
  }, [current]);
  const dataset = DATASETS.find(item => item.key === current);
  const [params] = useSearchParams();
  const edition = params.get(EDITION_PARAM);
  const tabPath = key => (edition ? `${datasetPath(key)}?${EDITION_PARAM}=${edition}` : datasetPath(key));

  return (
    <>
      <p><Link to={editionPath(edition)}>← AI detector comparison</Link></p>
      <nav className="detector-comparison__dataset-nav" aria-label="Datasets">
        {DATASETS.map(item => (
          <Link
            key={item.key} to={tabPath(item.key)} aria-current={item.key === current ? 'page' : undefined}
            className={`detector-comparison__dataset-tab${item.key === current ? ' detector-comparison__dataset-tab--current' : ''}`}
          >
            {item.label}
          </Link>
        ))}
      </nav>
      <h1>{dataset.title}<CreditsDagger /></h1>
    </>
  );
};

DatasetHeader.propTypes = { current: PropTypes.oneOf(DATASETS.map(item => item.key)).isRequired };

export default DatasetHeader;
