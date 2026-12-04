import request, { ensureOk } from '../../utils/request';
import { DETECTOR_ORDER, MODELS, CONDITION_ORDER, REFERENCE_ROWS } from './descriptions';

// The Dashboard's alert rule (any window above 0.9), shown for each Pangram version.
const ALERT_SUFFIX = ' alert';
export const ALERT_KEYS = ['Pangram 4 alert', 'Pangram 4.1 alert'];
// 'Pangram 4' is the stored name of every Pangram 4.0 comparison score: they were all scored
// before Pangram moved the model to 4.1 on 2026-10-19. The page labels it Pangram 4.0.

// Detectors drawn as bars in each grid cell, in a fixed order, each with a fixed color. The ids
// are kept in addresses and conclusions' selections, so they never change. Eight hues from the
// dataviz reference palette, with Pangram 4.0 and 4.1 as two lightness steps of one blue and
// Originality 5.0 Max a lighter step of 5.0's violet; Desklib takes a dark ochre. Checked with
// the dataviz palette validator in this order (2026-12-01): lightness band, chroma, CVD
// separation (worst adjacent pair 8.3) and normal-vision separation all pass. Five hues are
// under 3:1 against white, which the legend, cell labels and tables make up for.
export const BAR_DETECTORS = [
  { key: 'Pangram 4', id: 'p4', color: '#6aabf1' },
  { key: 'Pangram 4.1', id: 'p41', color: '#1b64be' },
  { key: 'Originality AI Allowance 40', id: 'a40', color: '#eb6834' },
  { key: 'Originality AI Allowance 15', id: 'a15', color: '#1baf7a' },
  { key: 'Originality 5.0', id: 'o5', color: '#6a4ce2' },
  { key: 'Originality 5.0 Max', id: 'o5m', color: '#a493f0' },
  { key: 'GPTZero 5.0b', id: 'gz', color: '#ec4647' },
  { key: 'ParaTrace v10', id: 'pt', color: '#008a17' },
  { key: 'Open Pangram EditLens Llama', id: 'opl', color: '#eda100' },
  { key: 'Open Pangram EditLens RoBERTa', id: 'opr', color: '#e87ba4' },
  { key: 'Desklib v1.01', id: 'dl', color: '#7a5c00' },
];

export const INDEX_PATH = '/detector_comparison';
const DATASET_KEYS = ['topics', 'known_human', 'short_texts'];
export const datasetPath = key => `${INDEX_PATH}/${DATASET_KEYS.includes(key) ? key : 'topics'}`;
// An edition of the introduction and conclusions; the newest is the index itself.
export const EDITION_PARAM = 'edition';
export const editionPath = edition => (edition ? `${INDEX_PATH}/editions/${edition}` : INDEX_PATH);

// Each dataset's data is large and the same for every view, so it is fetched once per page load.
const fetched = {};
const fetchOnce = (url, what) => {
  if (!fetched[url]) {
    fetched[url] = request(url)
      .then(response => ensureOk(response, what))
      .then(response => response.json())
      .catch((error) => { delete fetched[url]; throw error; });
  }
  return fetched[url];
};
export const fetchIndex = edition => fetchOnce(`${editionPath(edition)}.json`, 'detector comparison');
// A dataset is a published snapshot; the operator's introduction, which its views come from, is
// served live with the index. A dataset page opened from an earlier edition's conclusion uses
// that edition's views, or the newest ones if the edition is unknown.
const introFor = edition => (edition ? fetchIndex(edition).catch(() => fetchIndex()) : fetchIndex());
const withIntro = (dataset, edition) => Promise.all([dataset, introFor(edition)]).then(([data, index]) => ({ ...data, intro: index.intro }));
export const fetchOverview = edition => withIntro(fetchOnce(`${datasetPath('topics')}.json`, 'detector comparison topics'), edition);
export const fetchKnownHuman = edition => withIntro(fetchOnce(`${datasetPath('known_human')}.json`, 'detector comparison known human'), edition);
export const fetchShortTexts = edition => withIntro(fetchOnce(`${datasetPath('short_texts')}.json`, 'detector comparison short texts'), edition);

export const fetchUnit = id => request(`/detector_comparison/units/${id}.json`)
  .then(response => ensureOk(response, 'detector comparison unit'))
  .then(response => response.json());

// A unit's result for one detector, or for the Dashboard's alert rule on a Pangram version.
export const verdictFor = (unit, key) => {
  if (ALERT_KEYS.includes(key)) {
    const pangram = unit.scores[key.slice(0, -ALERT_SUFFIX.length)];
    return pangram ? { flagged: pangram.alert, label: pangram.alert ? 'Alert' : 'No alert', score: pangram.max } : null;
  }
  const score = unit.scores[key];
  if (!score) return null;
  return { flagged: score.flagged, label: score.label, score: score.document ?? score.mean };
};

export const tally = (units, key) => {
  const verdicts = units.map(unit => verdictFor(unit, key)).filter(Boolean);
  return { n: verdicts.length, k: verdicts.filter(verdict => verdict.flagged).length };
};

// Detectors with a result for any of the units, known ones first in a fixed order.
export const detectorsIn = (units) => {
  const present = new Set(units.flatMap(unit => Object.keys(unit.scores)));
  ALERT_KEYS.forEach((key) => {
    if (present.has(key.slice(0, -ALERT_SUFFIX.length))) present.add(key);
  });
  const known = DETECTOR_ORDER.filter(key => present.has(key));
  return known.concat([...present].filter(key => !DETECTOR_ORDER.includes(key)).sort());
};

const ordered = (values, order) => {
  const present = [...new Set(values.filter(Boolean))];
  return order.filter(value => present.includes(value)).concat(present.filter(value => !order.includes(value)).sort());
};

export const modelsIn = units => ordered(units.map(unit => unit.factors.model), Object.keys(MODELS));
export const conditionsIn = units => ordered(units.map(unit => unit.condition), CONDITION_ORDER);
export const topicsIn = units => [...new Set(units.map(unit => unit.factors.topic).filter(Boolean))].sort();

export const isGenerated = unit => unit.provenance === 'synthetic';
export const isAgpedia = unit => unit.provenance === 'agpedia';
export const isHuman = unit => unit.ground_truth === 'human';

// Which reference row a text belongs to (see REFERENCE_ROWS), or null for a generated text.
export const referenceKey = (unit, pairedIds) => {
  if (isAgpedia(unit)) return 'reference:agpedia';
  if (pairedIds.has(unit.id)) return 'reference:human';
  const row = REFERENCE_ROWS.find(reference => reference.version && reference.version === unit.factors.version);
  return row ? row.key : null;
};
export const pairedIdsOf = units => new Set(units.map(unit => unit.paired_unit_id).filter(Boolean));

// The topic of a paired human text, taken from the generated texts that point to it.
export const topicOfPair = (units, id) => units.find(unit => unit.paired_unit_id === id)?.factors.topic;

// The exact (Clopper–Pearson) 95% interval on a rate of k in n, by bisection on the binomial
// tails: the range of rates the sample cannot rule out. The tail is summed in log space, since
// its terms underflow for a few hundred texts.
const binomialCdf = (k, n, p) => {
  if (k < 0 || p >= 1) return k >= n ? 1 : 0;
  if (p <= 0) return 1;
  const logTerms = [n * Math.log(1 - p)];
  for (let i = 0; i < k; i += 1) {
    logTerms.push(logTerms[i] + Math.log((n - i) / (i + 1)) + Math.log(p / (1 - p)));
  }
  const largest = Math.max(...logTerms);
  return Math.min(1, Math.exp(largest) * logTerms.reduce((sum, term) => sum + Math.exp(term - largest), 0));
};
const bisect = (tooLow) => {
  let [low, high] = [0, 1];
  for (let step = 0; step < 60; step += 1) {
    const middle = (low + high) / 2;
    if (tooLow(middle)) low = middle;
    else high = middle;
  }
  return low;
};
export const upperBound = (k, n) => (k >= n ? 1 : bisect(p => binomialCdf(k, n, p) > 0.025));
export const lowerBound = (k, n) => (k <= 0 ? 0 : bisect(p => 1 - binomialCdf(k - 1, n, p) < 0.025));

export const percent = (k, n) => (n ? `${Math.round((100 * k) / n)}%` : '–');
export const formatScore = score => (score === null || score === undefined ? '–' : Number(score).toFixed(3));

// Shading for a share or a score in [0, 1]: blue-violet, stronger as it rises. Capped so the
// page's dark text keeps at least 4.5:1 contrast on the darkest shade.
export const shade = value => ({
  backgroundColor: `rgba(82, 72, 175, ${(0.04 + (0.5 * value)).toFixed(3)})`,
});
