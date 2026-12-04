"""December 2026 short-text round: where detectors stop being reliable on short texts.

Reads the table written by export_short_table.rb and the exclusion lists in
~/detector_short_texts/exclusions.json (non-prose student edits, AI replies with model chatter,
texts with rendered cite errors). An excluded pair is dropped for every detector. Bands are
each text's own sentence count, so an AI text that came out longer than its partner sits in
its own band; the paired section uses the student edit's band.

Detection rule as on the comparison page: any verdict short of human counts. The Pangram alert
column is the Dashboard's rule (a window above 0.9). Rates carry exact 95% intervals.

Sections:
  coverage   texts each detector scored, refused, or never received (Originality's 50 words)
  fp         false positives on student edits, by sentence band and by word count
  recall     detection of AI texts, by band and word count; Originality also over all texts
  models     detection by model and edit type
  pairs      matched pairs: AI flagged and its student partner not
  flagged    the student edits any detector flagged, with an excerpt (needs --units)

Usage:
    python short_texts_2026_12.py ~/detector_short_texts/short_table.csv all \\
        --exclusions ~/detector_short_texts/exclusions.json \\
        --units ~/detector_short_texts/student_edits.json
"""

import argparse
import json
import sys
from pathlib import Path

import pandas as pd

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / 'analysis'))
from readout import clopper_pearson  # noqa: E402

DETECTORS = ['Pangram 4.1', 'Originality 5.0', 'GPTZero 5.0b', 'ParaTrace v10']
ORIGINALITY = 'Originality 5.0'
BANDS = ['1', '2-3', '4-6', '7-12', '13+']
WORD_BINS = [0, 25, 50, 100, 200, 10_000]
WORD_LABELS = ['<25', '25-49', '50-99', '100-199', '200+']
SECTIONS = ['coverage', 'fp', 'recall', 'models', 'pairs', 'flagged']


def rate(series):
    k, n = int(series.sum()), int(series.count())
    if n == 0:
        return '-'
    low, high = clopper_pearson(k, n)
    return f'{k}/{n} ({100 * k / n:.1f}%, {100 * low:.1f}-{100 * high:.1f})'


def excluded_pairs(path):
    lists = json.loads(Path(path).expanduser().read_text())
    ids = set()
    for key, value in lists.items():
        if key == 'notes':
            continue
        for group in (value.values() if isinstance(value, dict) else [value]):
            ids.update(int(rev) for rev in group)
    return ids


def load(path, exclusions):
    df = pd.read_csv(path, low_memory=False)
    df['flagged'] = df['flagged'].map({True: True, False: False, 'true': True, 'false': False})
    df['pair_rev_id'] = df['pair_rev_id'].astype(int)
    df['band'] = df['band'].astype(str)
    df['human_band'] = df['human_band'].astype(str)
    df['words'] = pd.cut(df.word_count, WORD_BINS, right=False, labels=WORD_LABELS)
    # AI edits of an existing passage are labelled ai_assisted; both kinds are the AI side.
    df['side'] = df.ground_truth.map(lambda truth: 'student' if truth == 'human' else 'ai')
    dropped = df.pair_rev_id.isin(exclusions)
    units = df.drop_duplicates('unit_id')
    print(f'Excluded {units.pair_rev_id.isin(exclusions).sum()} texts in '
          f'{len(exclusions & set(units.pair_rev_id))} pairs; '
          f'{(~units.pair_rev_id.isin(exclusions)).sum()} texts remain.\n')
    return df[~dropped].copy()


def scored(df, detector):
    """Rows the detector returned a verdict for."""
    return df[(df.check_type == detector) & df.flagged.notna()].copy()


def coverage(df):
    print('## Coverage\n')
    units = df.drop_duplicates('unit_id')
    rows = []
    for detector in DETECTORS:
        for side in ['student', 'ai']:
            texts = units[units.side == side]
            d = df[(df.check_type == detector) & (df.side == side)]
            rows.append({'detector': detector, 'side': side, 'texts': len(texts),
                         'scored': int(d.flagged.notna().sum()),
                         'refused': int(d.error.notna().sum()),
                         'not sent': len(texts) - len(d),
                         'errors': ', '.join(sorted(d.error.dropna().unique()))})
    print(pd.DataFrame(rows).to_markdown(index=False))
    print('\nNot sent: under 50 words by our count, the Originality minimum.\n')


def by(df, column, order, value):
    rows = {}
    for key in order + ['all']:
        g = df if key == 'all' else df[df[column] == key]
        rows[key] = value(g)
    return rows


def fp(df):
    print('## False positives on student edits\n')
    student = df[df.side == 'student']
    for column, order, title in [('band', BANDS, 'sentence band'), ('words', WORD_LABELS, 'words')]:
        print(f'### By {title}\n')
        rows = []
        for detector in DETECTORS:
            d = scored(student, detector)
            rows.append({'detector': detector, **by(d, column, order, lambda g: rate(g.flagged))})
            if detector.startswith('Pangram'):
                rows.append({'detector': 'Pangram 4.1 alert (>0.9)',
                             **by(d, column, order, lambda g: rate(g.max_score > 0.9))})
            rows.append({'detector': f'{detector}: AI label',
                         **by(d, column, order, lambda g: rate(g.label == 'AI'))})
        print(pd.DataFrame(rows).to_markdown(index=False))
        print()


def recall(df):
    print('## Detection of AI texts\n')
    ai = df[df.side == 'ai']
    units = ai.drop_duplicates('unit_id')
    for column, order, title in [('band', BANDS, 'sentence band'), ('words', WORD_LABELS, 'words')]:
        print(f'### By {title}\n')
        rows = []
        for detector in DETECTORS:
            d = scored(ai, detector)
            rows.append({'detector': detector, **by(d, column, order, lambda g: rate(g.flagged))})
            if detector.startswith('Pangram'):
                rows.append({'detector': 'Pangram 4.1 alert (>0.9)',
                             **by(d, column, order, lambda g: rate(g.max_score > 0.9))})
            if detector == ORIGINALITY:
                flagged = units.unit_id.isin(d[d.flagged == True].unit_id)  # noqa: E712
                every = units.assign(hit=flagged)
                rows.append({'detector': f'{ORIGINALITY}, all texts (not sent = missed)',
                             **by(every, column, order, lambda g: rate(g.hit))})
        print(pd.DataFrame(rows).to_markdown(index=False))
        print()


def models(df):
    print('## Detection by model and edit type\n')
    ai = df[df.side == 'ai']
    for column in ['model', 'edit_type']:
        order = sorted(ai[column].dropna().unique())
        rows = []
        for detector in DETECTORS:
            d = scored(ai, detector)
            rows.append({'detector': detector, **by(d, column, order, lambda g: rate(g.flagged))})
        table = pd.DataFrame(rows).set_index('detector').T
        print(table.to_markdown())
        print()
    print('Fable 5.2 wrote only the last 49 Fable pairs; Qwen 3.6 27B (no web search) took the '
          'Gemini pairs left when Gemini credits ran out.\n')


def pairs(df):
    print('## Matched pairs (student band)\n')
    print('Pairs where the detector scored both texts. Separated: AI flagged, student not.\n')
    rows = []
    for detector in DETECTORS:
        d = scored(df, detector)
        student = d[d.side == 'student'].set_index('pair_rev_id')[['flagged', 'band']]
        ai = d[d.side == 'ai'].set_index('pair_rev_id')[['flagged']]
        both = student.join(ai, lsuffix='_student', rsuffix='_ai', how='inner')
        both[['flagged_student', 'flagged_ai']] = both[['flagged_student', 'flagged_ai']].astype(bool)
        for band in BANDS + ['all']:
            g = both if band == 'all' else both[both.band == band]
            if g.empty:
                continue
            rows.append({'detector': detector, 'student band': band, 'pairs': len(g),
                         'separated': rate(g.flagged_ai & ~g.flagged_student),
                         'both flagged': int((g.flagged_ai & g.flagged_student).sum()),
                         'neither': int((~g.flagged_ai & ~g.flagged_student).sum()),
                         'student only': int((~g.flagged_ai & g.flagged_student).sum())})
    print(pd.DataFrame(rows).to_markdown(index=False))
    print()


def flagged(df, units_path):
    print('## Student edits flagged by any detector\n')
    texts = {}
    if units_path:
        units = json.loads(Path(units_path).expanduser().read_text())
        texts = {u['rev_id']: u['plain_text'] for u in units}
    student = df[(df.side == 'student') & (df.flagged == True)]  # noqa: E712
    rows = []
    for rev, g in student.groupby('pair_rev_id'):
        excerpt = ' '.join(texts.get(rev, '').split())[:140]
        rows.append({'rev': rev, 'words': g.word_count.iloc[0], 'band': g.band.iloc[0],
                     'flagged by': ', '.join(f'{c} ({l})' for c, l in zip(g.check_type, g.label)),
                     'excerpt': excerpt})
    rows.sort(key=lambda row: (-row['flagged by'].count('('), row['words']))
    print(pd.DataFrame(rows).to_markdown(index=False))
    print()


def main():
    parser = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    parser.add_argument('table')
    parser.add_argument('section', choices=SECTIONS + ['all'])
    parser.add_argument('--exclusions', default='~/detector_short_texts/exclusions.json')
    parser.add_argument('--units', help='student_edits.json, for excerpts in the flagged section')
    args = parser.parse_args()
    df = load(args.table, excluded_pairs(args.exclusions))
    for section in (SECTIONS if args.section == 'all' else [args.section]):
        if section == 'flagged':
            flagged(df, args.units)
        else:
            globals()[section](df)


if __name__ == '__main__':
    main()
