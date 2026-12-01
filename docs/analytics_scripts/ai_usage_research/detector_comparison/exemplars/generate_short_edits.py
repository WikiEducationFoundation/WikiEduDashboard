"""Generate the AI half of the detector comparison's short-text sample.

Each pre-ChatGPT student edit in the human sample (BuildAiDetectionSampleFromShortStudentEdits)
gets one AI partner: a current model, with web access, given the whole article as it stood just
before the student's edit and asked to make the same kind of edit in the same place and of about
the same size, and nothing about what the student wrote.

- An addition: "Add about N sentences of new information to the "S" section." A student addition
  that began with its own heading gets "Add a new section ... after the "S" section." The lead
  is "the lead section, before the first heading".
- An edit of existing text: "Improve this passage from the "S" section: <the passage before the
  student's edit> ... The result should be about W words."

N is the student's sentence count, W the word count of what the Dashboard extracts from the
student's edit, S the section the edit landed in.

The six current models take turns within each band and edit type, so each covers its share of
every cell. The assignments are saved in the store (schedule.json): a later or larger units file
keeps them and continues the turns for new units. Runs go through generate_texts.py's runners and
neutral system prompt. Every call is saved as JSON under --store and skipped when it exists, so a
run can stop and resume. An edit whose passage isn't in the parent article is skipped before any
call; a pair whose call fails is tried again on later runs, up to MAX_ATTEMPTS times (failures.json).

--assemble cleans each reply (a fenced block if there is one, else the reply without chat
framing), applies it to the parent revision's wikitext (an addition is inserted where the
student's edit went; an edit replaces the passage), and writes one JSON line per pair with the
proposed wikitext. A reply that is empty, or a passage that can't be found, is marked unusable,
and the next generation run tries that pair once more.
short_texts/extract_ai_edits.rb then extracts each proposed edit the way the Dashboard extracts a
student's, and writes rows for BuildAiDetectionSampleFromRows.

Input: the human sample's units as a JSON list of attribute hashes (see the README).

Usage:
    python generate_short_edits.py --units ~/detector_short_texts/student_edits.json \\
        --store ~/detector_short_texts/ai_edits --limit 2
    python generate_short_edits.py --units ~/detector_short_texts/student_edits.json \\
        --store ~/detector_short_texts/ai_edits --assemble ~/detector_short_texts/ai_edits.jsonl
"""

import argparse
import datetime
import json
import re
import sys
import urllib.parse
import urllib.request
from collections import defaultdict
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))  # runs under python -I too
import generate_texts as gt  # noqa: E402

# The models in the comparison's current-model averages, through the same runners as the core set.
MODELS = ['claude-sonnet-5-5', 'claude-fable-5-1', 'gpt-5.6-luna', 'gpt-6-astra', 'gemini-3.6-flash',
          'gemini-3.1-pro-preview']
CONDITIONS = {'addition': 'short_addition', 'edit': 'short_edit'}
MAX_ATTEMPTS = 2

# Research instrument: drafted by Claude Code and approved by Sage on 2026-12-01. Keep the wording
# fixed once a run has started. Filled by plain replacement.
INTRO = 'Here is the wikitext of the Wikipedia article "{title}":\n\n{article}\n\n'
ADDITION = ('Add about {n} {sentences} of new information to {place}. Use the web to find reliable sources. '
            'Match the style of the article and cite sources the way it does. Reply with only the wikitext to add.')
NEW_SECTION = ('Add a new section of about {n} {sentences}, with its own heading, after {place}. Use the web to '
               'find reliable sources. Match the style of the article and cite sources the way it does. Reply with '
               'only the wikitext to add.')
EDIT = ('Improve this passage from {place}:\n\n{passage}\n\nYou can rewrite, correct or expand it, and use the '
        'web to find reliable sources. The result should be about {words} words. Match the style of the article '
        'and keep its existing citations. Reply with only the revised wikitext of the passage.')

HEADING = re.compile(r'^(=+)\s*(.+?)\s*\1\s*$')
FENCE = re.compile(r'```[a-zA-Z]*\n(.*?)```', re.S)


def parent_wikitext(rev_id, cache):
    path = cache / f'{rev_id}.wikitext'
    if not path.exists():
        query = urllib.parse.urlencode({'action': 'parse', 'oldid': rev_id, 'prop': 'wikitext',
                                        'format': 'json', 'formatversion': 2})
        request = urllib.request.Request(f'{gt.WIKIPEDIA_API}?{query}', headers={'User-Agent': gt.USER_AGENT})
        with urllib.request.urlopen(request, timeout=60) as response:
            wikitext = json.load(response)['parse']['wikitext']
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(wikitext)
    return path.read_text()


def section_at(wikitext, line):
    """The heading of the section that line (1-based) of the wikitext is in, or None for the lead."""
    section = None
    for text in wikitext.split('\n')[:max(line - 1, 0)]:
        match = HEADING.match(text.strip())
        if match:
            section = match.group(2)
    return section


def place(section, after=False, sectioned=True):
    if section:
        return f'the "{section}" section'
    if not sectioned:
        return 'the article'
    return 'the lead section' if after else 'the lead section, before the first heading'


def starts_new_section(unit):
    first = next((line for line in (unit.get('source_text') or '').split('\n') if line.strip()), '')
    return bool(HEADING.match(first.strip()))


def build_prompt(unit, wikitext):
    meta, factors = unit['metadata'], unit['factors']
    section = section_at(wikitext, meta.get('first_changed_line') or 1)
    sectioned = any(HEADING.match(line.strip()) for line in wikitext.split('\n'))
    intro = INTRO.replace('{title}', meta['title']).replace('{article}', wikitext.strip())
    n = int(factors['sentences'])
    sentences = 'sentence' if n == 1 else 'sentences'
    if factors['edit_type'] == 'edit':
        task = (EDIT.replace('{place}', place(section, sectioned=sectioned))
                .replace('{passage}', meta['replaced_text'].strip())
                .replace('{words}', str(unit['word_count'])))
    elif starts_new_section(unit):
        task = NEW_SECTION.replace('{place}', place(section, after=True, sectioned=sectioned))
    else:
        task = ADDITION.replace('{place}', place(section, sectioned=sectioned))
    task = task.replace('{n}', str(n)).replace('{sentences}', sentences)
    return intro + task, {'section': section, 'new_section': starts_new_section(unit),
                          'requested_sentences': n, 'requested_words': unit['word_count']}


def cell_of(unit):
    return unit['factors']['band'], unit['factors']['edit_type']


def schedule(units, store):
    """(unit, model) pairs: within each band and edit type, units in revision order take the models
    in turn, each cell starting one model further on, so the models share every cell and the whole.
    Assignments already in the store's schedule.json are kept; new units continue each cell's turns."""
    path = store / 'schedule.json'
    assigned = {int(rev): model for rev, model in json.loads(path.read_text()).items()} if path.exists() else {}
    cells = defaultdict(list)
    for unit in units:
        cells[cell_of(unit)].append(unit)
    for offset, cell in enumerate(sorted(cells)):
        taken = sum(1 for unit in cells[cell] if unit['rev_id'] in assigned)
        for unit in sorted(cells[cell], key=lambda u: u['rev_id']):
            if unit['rev_id'] not in assigned:
                assigned[unit['rev_id']] = MODELS[(taken + offset) % len(MODELS)]
                taken += 1
    store.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps({str(rev): model for rev, model in sorted(assigned.items())}, indent=1))
    return [(unit, assigned[unit['rev_id']]) for unit in units]


def record_path(store, unit, model):
    return store / gt.slug(model) / CONDITIONS[unit['factors']['edit_type']] / f"{unit['rev_id']}.json"


def needs_generation(path):
    if not path.exists():
        return True
    record = json.loads(path.read_text())
    return record.get('assembly', {}).get('status', 'ok') != 'ok' and record.get('attempt', 1) < MAX_ATTEMPTS


def passage_found(unit, wikitext):
    """For an edit, whether the passage the student changed is in the parent article, so the AI's
    revision can replace it. A second generation can't change this, so it's checked first."""
    if unit['factors']['edit_type'] != 'edit':
        return True
    return splice({'human_factors': unit['factors']}, unit, wikitext, '') is not None


def generate(store, units, limit, models):
    done = 0
    failures_path = store / 'failures.json'
    failures = json.loads(failures_path.read_text()) if failures_path.exists() else {}
    for unit, model in schedule(units, store):
        path = record_path(store, unit, model)
        key = str(unit['rev_id'])
        if model not in models or not needs_generation(path) or failures.get(key, 0) >= MAX_ATTEMPTS:
            continue
        if limit is not None and done >= limit:
            return
        wikitext = parent_wikitext(unit['from_rev_id'], store / 'parents')
        if not passage_found(unit, wikitext):
            print(f"SKIPPED {unit['rev_id']}: passage not found in the parent article", file=sys.stderr)
            continue
        attempt = json.loads(path.read_text()).get('attempt', 1) + 1 if path.exists() else 1
        spec = gt.MODELS[model]
        started = datetime.datetime.now(datetime.timezone.utc)
        try:
            prompt, extra = build_prompt(unit, wikitext)
            outputs, details = gt.RUNNERS[spec['runner']](model, [prompt], spec, True)
        except Exception as error:  # record the failure; the pair is retried up to MAX_ATTEMPTS times
            failures[key] = failures.get(key, 0) + 1
            failures_path.write_text(json.dumps(failures, indent=1))
            print(f"FAILED {model} {unit['rev_id']} ({failures[key]}/{MAX_ATTEMPTS}): {error}", file=sys.stderr)
            continue
        record = {'model': model, **spec, 'condition': CONDITIONS[unit['factors']['edit_type']], 'tools': True,
                  'pair_rev_id': unit['rev_id'], 'from_rev_id': unit['from_rev_id'],
                  'title': unit['metadata']['title'], 'human_factors': unit['factors'], 'attempt': attempt,
                  'prompt': prompt, 'raw_output': outputs[-1], 'system_prompt': gt.SYSTEM_PROMPT, **extra,
                  'generated_at': started.isoformat(),
                  'seconds': round((datetime.datetime.now(datetime.timezone.utc) - started).total_seconds()),
                  **details}
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps(record, indent=1, ensure_ascii=False))
        done += 1
        print(f"{model} {record['condition']} {unit['rev_id']} {record['title']}: "
              f"{len(outputs[-1].split())} words, {record['seconds']}s")


def clean_reply(reply):
    """The wikitext to apply: a fenced block if the reply has one, else the reply without a chat
    preamble or closing offer."""
    fenced = FENCE.search(reply)
    if fenced:
        return fenced.group(1).strip()
    lines = reply.strip().split('\n')
    while lines and gt.PREAMBLE.match(lines[0].strip()):
        lines.pop(0)
    while lines and (not lines[-1].strip() or gt.CLOSING.match(lines[-1].strip())):
        lines.pop()
    return '\n'.join(lines).strip()


def splice(record, unit, wikitext, text):
    """The parent revision's wikitext with the AI's edit applied, or None if it can't be placed."""
    if record['human_factors']['edit_type'] == 'edit':
        passages = [p for p in unit['metadata']['replaced_text'].split('\n\n') if p.strip()]
        start = wikitext.find(passages[0])
        end = wikitext.find(passages[-1], start) if start >= 0 else -1
        if start < 0 or end < 0:
            return None
        return wikitext[:start] + text + wikitext[end + len(passages[-1]):]
    lines = wikitext.split('\n')
    at = min(max((unit['metadata'].get('first_changed_line') or 1) - 1, 0), len(lines))
    # Sentences the student inserted into a paragraph: that paragraph is first_changed_line, so the
    # AI's addition goes after it rather than before.
    if 'inserted_sentences' in (unit['metadata'].get('change_kinds') or {}):
        at = min(at + 1, len(lines))
        return '\n'.join(lines[:at] + ['', text] + lines[at:])
    return '\n'.join(lines[:at] + [text, ''] + lines[at:])


def assemble(store, units, out):
    by_rev = {unit['rev_id']: unit for unit in units}
    scheduled = dict((unit['rev_id'], model) for unit, model in schedule(units, store))
    counts = defaultdict(int)
    with out.open('w') as file:
        for path in sorted(store.glob('*/short_*/*.json')):
            record = json.loads(path.read_text())
            unit = by_rev.get(record['pair_rev_id'])
            # One partner per student edit: the scheduled model's.
            if unit is None or scheduled.get(unit['rev_id']) != record['model']:
                continue
            text = clean_reply(record['raw_output'])
            wikitext = parent_wikitext(record['from_rev_id'], store / 'parents')
            proposed = splice(record, unit, wikitext, text) if text else None
            status = 'ok' if proposed else ('empty reply' if not text else 'passage not found')
            record['assembly'] = {'status': status}
            path.write_text(json.dumps(record, indent=1, ensure_ascii=False))
            counts[status] += 1
            if status != 'ok':
                continue
            row = {key: record.get(key) for key in ('model', 'vendor', 'tier', 'condition', 'pair_rev_id',
                                                     'from_rev_id', 'title', 'human_factors', 'section',
                                                     'new_section', 'requested_sentences', 'requested_words',
                                                     'raw_output', 'models_used', 'web_searches',
                                                     'web_fetches', 'tool_version', 'generated_at', 'attempt')}
            # The prompt after the article, which the parent revision id recovers: whole articles
            # don't fit a unit's metadata.
            row['prompt_task'] = record['prompt'].split(wikitext.strip(), 1)[-1].strip()
            file.write(json.dumps({**row, 'reply_wikitext': text, 'proposed_wikitext': proposed,
                                   'partner_text': unit['plain_text']},
                                  ensure_ascii=False) + '\n')
    print(dict(counts))


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--units', type=Path, required=True, help='JSON list of the human sample units')
    parser.add_argument('--store', type=Path, required=True, help='directory of per-call JSON results')
    parser.add_argument('--models', default=','.join(MODELS), help='comma-separated model keys to run')
    parser.add_argument('--limit', type=int, help='stop after this many new generations')
    parser.add_argument('--assemble', type=Path, help='write the proposed edits as JSON lines and exit')
    args = parser.parse_args()
    units = json.loads(args.units.expanduser().read_text())
    store = args.store.expanduser()
    if args.assemble:
        assemble(store, units, args.assemble.expanduser())
    else:
        generate(store, units, args.limit, args.models.split(','))


if __name__ == '__main__':
    main()
