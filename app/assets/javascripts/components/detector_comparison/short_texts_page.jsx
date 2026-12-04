/* eslint-disable i18next/no-literal-string */
// English-only research page: no i18n, by decision (see descriptions.js). Written by
// Claude Code at Sage Ross's direction (2026-12-03).
import React, { useEffect, useMemo, useState } from 'react';
import PropTypes from 'prop-types';
import { Link, useSearchParams } from 'react-router-dom';
import { DETECTORS, EXPLANATIONS_AUTHORSHIP_NOTE, MODELS } from './descriptions';
import {
  BAR_DETECTORS, EDITION_PARAM, fetchShortTexts, formatScore, lowerBound, shade, upperBound, verdictFor
} from './data';
import { useSelection } from './selection';
import { ActiveView, TABLE_ID } from './curated_views';
import { DetectorList } from './explanations';
import DatasetHeader from './dataset_header';
import AuthorshipNote, { AuthorshipDagger } from './authorship_note';
import VerdictChip from './verdict_chip';

const FIRST_ROWS = 50;
// Each text's own length: its sentence band (set when the sample was built) or its word count.
const SENTENCE_BANDS = ['1', '2-3', '4-6', '7-12', '13+'];
const WORD_BANDS = [
  { key: '<25', below: 25 }, { key: '25-49', below: 50 }, { key: '50-99', below: 100 },
  { key: '100-199', below: 200 }, { key: '200+', below: Infinity },
];
const LENGTHS = {
  sentences: { label: 'Sentences', bands: SENTENCE_BANDS, of: unit => unit.band },
  words: { label: 'Words', bands: WORD_BANDS.map(band => band.key), of: unit => WORD_BANDS.find(band => unit.words < band.below)?.key },
};
const LENGTH_PARAM = 'length';
const SIDES = { student: 'Student edit', ai: 'AI edit' };

const label = detector => DETECTORS[detector.key]?.label || detector.key;
const modelLabel = model => MODELS[model]?.label || model;
const interval = (k, n) => `${(100 * lowerBound(k, n)).toFixed(1)}–${(100 * upperBound(k, n)).toFixed(1)}%`;

// One cell: the share of texts a detector flagged, with its count and 95% interval. A detector
// that scored none of the texts (Originality's 50-word minimum) shows a dash.
const RateCell = ({ units, detector }) => {
  const verdicts = units.map(unit => verdictFor(unit, detector.key)).filter(Boolean);
  const n = verdicts.length;
  if (!n) return <td className="detector-comparison__rate">–</td>;
  const k = verdicts.filter(verdict => verdict.flagged).length;
  return (
    <td className="detector-comparison__rate" style={shade(k / n)}>
      <strong>{Math.round((100 * k) / n)}%</strong>
      <span className="detector-comparison__help"> {k}/{n}<br />{interval(k, n)}</span>
    </td>
  );
};

RateCell.propTypes = { units: PropTypes.array.isRequired, detector: PropTypes.object.isRequired };

// Rows of texts (a length band, a model) against the detectors shown.
const RateTable = ({ caption, rowHeading, rows, detectors }) => (
  <div className="detector-comparison__scroll">
    <table className="table detector-comparison__short-rates">
      <caption>{caption}</caption>
      <thead>
        <tr>
          <th scope="col">{rowHeading}</th>
          <th scope="col">Texts</th>
          {detectors.map(detector => <th scope="col" key={detector.id}>{label(detector)}</th>)}
        </tr>
      </thead>
      <tbody>
        {rows.map(row => (
          <tr key={row.key}>
            <th scope="row">{row.label}</th>
            <td>{row.units.length}</td>
            {detectors.map(detector => <RateCell key={detector.id} units={row.units} detector={detector} />)}
          </tr>
        ))}
      </tbody>
    </table>
  </div>
);

RateTable.propTypes = {
  caption: PropTypes.string.isRequired, rowHeading: PropTypes.string.isRequired,
  rows: PropTypes.array.isRequired, detectors: PropTypes.array.isRequired
};

const bandRows = (units, length) => LENGTHS[length].bands
  .map(band => ({ key: band, label: band, units: units.filter(unit => LENGTHS[length].of(unit) === band) }))
  .filter(row => row.units.length)
  .concat([{ key: 'all', label: 'All lengths', units }]);

// Every text with each shown detector's score, with its pair; filtered to one side and band.
const Texts = ({ units, detectors, length }) => {
  const [side, setSide] = useState('student');
  const [band, setBand] = useState('');
  const [showAll, setShowAll] = useState(false);
  const top = unit => Math.max(-1, ...detectors.map(detector => verdictFor(unit, detector.key)?.score ?? -1));
  const shown = units.filter(unit => unit.side === side && (!band || LENGTHS[length].of(unit) === band))
    .sort((a, b) => top(b) - top(a));
  const rows = showAll ? shown : shown.slice(0, FIRST_ROWS);

  return (
    <>
      <div className="detector-comparison__filter detector-comparison__filter--inline">
        <label htmlFor="dc-short-side">Texts </label>
        <select id="dc-short-side" value={side} onChange={event => setSide(event.target.value)}>
          {Object.entries(SIDES).map(([key, text]) => <option key={key} value={key}>{text}s</option>)}
        </select>
        {' '}
        <label htmlFor="dc-short-band">{LENGTHS[length].label} </label>
        <select id="dc-short-band" value={band} onChange={event => setBand(event.target.value)}>
          <option value="">All</option>
          {LENGTHS[length].bands.map(key => <option key={key} value={key}>{key}</option>)}
        </select>
      </div>
      <div className="detector-comparison__scroll">
        <table className="table detector-comparison__baseline-texts">
          <thead>
            <tr>
              <th scope="col">Text</th>
              <th scope="col">Words</th>
              <th scope="col">Sentences</th>
              {side === 'ai' && <th scope="col">Model</th>}
              {detectors.map(detector => <th scope="col" key={detector.id}>{label(detector)}</th>)}
            </tr>
          </thead>
          <tbody>
            {rows.map(unit => (
              <tr key={unit.id}>
                <th scope="row">
                  <Link to={`/detector_comparison/units/${unit.id}`}>{unit.title || `Text ${unit.id}`}</Link>
                  {unit.url && <> · <a href={unit.url}>diff</a></>}
                  {unit.partner_id && <> · <Link to={`/detector_comparison/units/${unit.partner_id}`}>{side === 'ai' ? 'student edit' : 'AI edit'}</Link></>}
                </th>
                <td>{unit.words?.toLocaleString()}</td>
                <td>{unit.band}</td>
                {side === 'ai' && <td>{modelLabel(unit.model)}</td>}
                {detectors.map((detector) => {
                  const verdict = verdictFor(unit, detector.key);
                  return (
                    <td key={detector.id} className="detector-comparison__baseline-score">
                      {verdict ? formatScore(verdict.score) : '–'}
                      {verdict?.flagged && <> <VerdictChip verdict={verdict} /></>}
                    </td>
                  );
                })}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      <p className="detector-comparison__help">Sorted by the highest score among the detectors shown.</p>
      {!showAll && shown.length > FIRST_ROWS && (
        <button type="button" className="button" onClick={() => setShowAll(true)}>Show all {shown.length.toLocaleString()} texts</button>
      )}
    </>
  );
};

Texts.propTypes = { units: PropTypes.array.isRequired, detectors: PropTypes.array.isRequired, length: PropTypes.string.isRequired };

const Explanations = ({ excluded }) => (
  <section className="detector-comparison__explanations">
    <h2>How to read this page<AuthorshipDagger /></h2>

    <h3>The texts</h3>
    <p>
      Each student edit is one revision a student made to an English Wikipedia article in a Wiki Education course before
      ChatGPT&apos;s release: the prose it added, or the passage it changed, from one sentence to about 300 words. They were
      sampled evenly across five lengths, from one sentence to thirteen or more, and across edits that only added text and
      edits that changed existing text. Each one is paired with an AI edit of the same article, in the same section, asking for
      about the same amount of text: &ldquo;add about N sentences to this section&rdquo;, or &ldquo;improve this
      passage&rdquo;, with nothing about what the student wrote. The AI edits came from the current models of the 16-topic
      dataset, with web search; Claude Fable 5.2 wrote the last Fable pairs after its release, and Qwen3.6 27B, without web
      search, wrote the Gemini pairs left when Gemini credits ran out.
    </p>
    <p>
      Pairs were left out where either text isn&apos;t prose a detector should judge
      {excluded && ` (${excluded} pairs)`}: student edits that were pasted reference lists, lists, bare headings, drafting
      notes or redirects; AI replies that included the model&apos;s own commentary along with the edit; and texts with a
      rendered citation error message. Leaving out the whole pair keeps every detector on the same texts.
    </p>

    <h3>The tables</h3>
    <ul>
      <li>
        <strong>Lengths</strong>: each text is counted at its own length, so an AI edit that came out longer than its student
        edit sits in a longer band. Switch between sentence bands and word counts above the tables.
      </li>
      <li>
        <strong>Rates</strong>: the share of texts each detector&apos;s own verdict found AI in, as on the other pages (any
        verdict short of human), with the count and an exact 95% confidence interval (Clopper–Pearson). On student edits every
        detection is a false positive; on AI edits, every text not detected is a miss.
      </li>
      <li>
        <strong>Originality.ai</strong> doesn&apos;t score texts under 50 words, so it has no result for most texts of one to
        three sentences.
      </li>
      <li>
        <strong>Texts</strong>: each text links to its page, with every detector&apos;s full result, to the diff of the
        student&apos;s edit, and to the other text of its pair.
      </li>
    </ul>

    <DetectorList />
  </section>
);

Explanations.propTypes = { excluded: PropTypes.number };

// The short-text dataset: where detectors stop being reliable as texts get shorter.
const ShortTextsPage = () => {
  const [data, setData] = useState(null);
  const [failed, setFailed] = useState(false);
  const options = useMemo(() => ({ models: [], strategies: [], topics: [], detectors: BAR_DETECTORS.map(detector => detector.id) }), []);
  const { selection, toggle } = useSelection(options);
  const [params, setParams] = useSearchParams();
  const edition = params.get(EDITION_PARAM);
  const length = params.get(LENGTH_PARAM) === 'words' ? 'words' : 'sentences';
  const setLength = (value) => {
    const next = new URLSearchParams(params);
    if (value === 'words') next.set(LENGTH_PARAM, value);
    else next.delete(LENGTH_PARAM);
    setParams(next, { replace: true });
  };
  useEffect(() => {
    fetchShortTexts(edition).then(setData).catch(() => setFailed(true));
  }, [edition]);

  if (failed) return <div className="container detector-comparison"><p>The comparison data could not be loaded.</p></div>;
  if (!data) return <div className="container detector-comparison"><DatasetHeader current="short_texts" /><p>Loading…</p></div>;

  const scored = new Set(data.units.flatMap(unit => Object.keys(unit.scores)));
  const available = BAR_DETECTORS.filter(detector => scored.has(detector.key));
  const detectors = available.filter(detector => selection.detectors.includes(detector.id));
  const student = data.units.filter(unit => unit.side === 'student');
  const ai = data.units.filter(unit => unit.side === 'ai');
  const models = [...new Set(ai.map(unit => unit.model))]
    .sort((a, b) => Object.keys(MODELS).indexOf(a) - Object.keys(MODELS).indexOf(b));
  const modelRows = models.map(model => ({ key: model, label: modelLabel(model), units: ai.filter(unit => unit.model === model) }))
    .concat([{ key: 'all', label: 'All models', units: ai }]);
  const excluded = Object.values(data.excluded || {}).reduce((sum, count) => sum + count, 0);

  return (
    <div className="container detector-comparison">
      <DatasetHeader current="short_texts" />
      <section id={TABLE_ID}>
        <ActiveView views={data.intro?.views || []} dataset="short_texts" />
        <fieldset className="detector-comparison__filter detector-comparison__filter--inline">
          <legend>Detectors</legend>
          {available.map(detector => (
            <label key={detector.id} htmlFor={`dc-short-${detector.id}`} className="detector-comparison__filter-option">
              <input
                id={`dc-short-${detector.id}`} type="checkbox" checked={selection.detectors.includes(detector.id)}
                onChange={() => toggle('detectors', detector.id)}
              />
              <svg width="10" height="10" aria-hidden="true"><rect width="10" height="10" rx="2" fill={detector.color} /></svg>
              {label(detector)}
            </label>
          ))}
        </fieldset>
        <fieldset className="detector-comparison__filter detector-comparison__filter--inline">
          <legend>Length</legend>
          {Object.entries(LENGTHS).map(([key, value]) => (
            <label key={key} htmlFor={`dc-short-length-${key}`} className="detector-comparison__filter-option">
              <input id={`dc-short-length-${key}`} type="radio" name="dc-short-length" checked={length === key} onChange={() => setLength(key)} />
              {value.label}
            </label>
          ))}
        </fieldset>
        <h2>{student.length.toLocaleString()} student edits and {ai.length.toLocaleString()} AI edits</h2>
        <RateTable
          caption="Student edits detected as AI (false positives)" rowHeading={LENGTHS[length].label}
          rows={bandRows(student, length)} detectors={detectors}
        />
        <RateTable
          caption="AI edits detected" rowHeading={LENGTHS[length].label}
          rows={bandRows(ai, length)} detectors={detectors}
        />
        <RateTable caption="AI edits detected, by model" rowHeading="Model" rows={modelRows} detectors={detectors} />
        <h2>Texts</h2>
        <Texts units={data.units} detectors={detectors} length={length} />
      </section>

      <Explanations excluded={excluded || null} />
      <AuthorshipNote generatedAt={data.generated_at} note={EXPLANATIONS_AUTHORSHIP_NOTE} />
    </div>
  );
};

export default ShortTextsPage;
