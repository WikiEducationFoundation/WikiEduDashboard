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
run can stop and resume. An edit whose passage can't be placed in the parent article (missing,
repeated, or in pieces with other text between them) is skipped before any call. Each pair gets at
most MAX_ATTEMPTS model calls, counted in attempts.json whether a call fails or its reply is
unusable. A parent article that can't be fetched skips the pair for this run. A call that fails on
the account's spend or usage limit (USAGE_LIMIT) isn't counted, and that vendor makes no more calls
in the run; the other vendors carry on, and a later run picks up the vendor's pairs where it
stopped, so a run can be spread out over the limits with --models and --limit. --replace hands
the pairs of some models that have no reply yet to another model (see replace_models).

--assemble cleans each reply (the longest fenced block if there is one, else the reply without
chat framing or notes to the writer), checks it, applies it to the parent revision's wikitext (an
addition is inserted where the student's edit went; an edit replaces the passage), and writes one
JSON line per usable pair with the proposed wikitext. Unusable replies are marked with a reason and
tried again while the pair has attempts left: empty, a refusal, far longer than asked (a whole
article), or copied: more than COPY_LIMIT of the reply's 8-word runs already in the article or in
the student's edit, which the model could find on the live article with its web access.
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
import os
import re
import sys
import time
import urllib.parse
import urllib.request
from collections import defaultdict
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))  # runs under python -I too
import generate_texts as gt  # noqa: E402

# The models in the comparison's current-model averages, through the same runners as the core set. New
# units go to Fable 5.2; Fable 5.1 keeps the replies it wrote before 5.2 came out (2026-12-03).
MODELS = ['claude-sonnet-5-5', 'claude-fable-5-2', 'gpt-5.6-luna', 'gpt-6-astra', 'gemini-3.6-flash',
          'gemini-3.1-pro-preview']
CONDITIONS = {'addition': 'short_addition', 'edit': 'short_edit'}
MAX_ATTEMPTS = 2
# Share of a reply's 8-word runs found in the parent article or the student's edit above which the
# reply counts as copied rather than written.
COPY_LIMIT = 0.2
SHINGLE = 8
# For prompt_limit: tokens kept free for a reply, and a cautious characters-per-token for wikitext.
REPLY_TOKENS = 4_096
CHARS_PER_TOKEN = 3.3
# A failed call whose error says the account is out of money or quota: Claude Code's spend and
# 5-hour limits (seen 2026-12-01), Codex's usage limit and "Your workspace is out of credits" (seen
# 2026-12-02), and the Gemini API's 402 (prepaid credits depleted) or 429 once
# generate_texts.gemini_request has run out of retries.
USAGE_LIMIT = re.compile(r'spend limit|usage limit|hit your \S+( \S+)? limit|out of credits|(?m:^429:)|'
                         r'RESOURCE_EXHAUSTED|quota', re.IGNORECASE)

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
REFUSAL = re.compile(r"^\W*(i(?:'m| am)? (?:sorry|unable|can(?:not|'t))|as an ai\b|i do(?:n't| not) have (?:access|the ability))",
                     re.I)
REF = re.compile(r'<ref[^>]*/>|<ref[^>]*>.*?</ref>', re.S)
TEMPLATE = re.compile(r'\{\{[^{}]*\}\}')
LINK = re.compile(r'\[\[(?:[^\]|]*\|)?([^\]]*)\]\]')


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


def needs_generation(path, calls):
    """No usable record yet, and model calls left."""
    if calls >= MAX_ATTEMPTS:
        return False
    return not path.exists() or json.loads(path.read_text()).get('assembly', {}).get('status', 'ok') != 'ok'


def passages(unit):
    return [p for p in (unit['metadata'].get('replaced_text') or '').split('\n\n') if p.strip()]


def passage_problem(unit, wikitext):
    """For an edit, why the passage the student changed can't be replaced in the parent article, or
    None. Each paragraph must appear exactly once, and with only whitespace between them: a passage
    in pieces would take the text between the pieces with it. A second generation can't change any
    of this, so it's checked before calling a model."""
    if unit['factors']['edit_type'] != 'edit':
        return None
    pieces = passages(unit)
    if not pieces:
        return 'no passage'
    if any(wikitext.count(piece) == 0 for piece in pieces):
        return 'passage not found'
    if any(wikitext.count(piece) > 1 for piece in pieces):
        return 'passage repeated'
    starts = [wikitext.index(piece) for piece in pieces]
    gaps = [wikitext[start + len(piece):following] for start, piece, following in zip(starts, pieces, starts[1:])]
    if starts != sorted(starts) or any(gap.strip() for gap in gaps):
        return 'passage in pieces'
    return None


def read_attempts(attempts_path, tries=10):
    """attempts.json, read again after a moment if it's caught half-written by a run started before
    count_call renamed its writes into place (2026-12-03)."""
    for _ in range(tries - 1):
        try:
            return json.loads(attempts_path.read_text()) if attempts_path.exists() else {}
        except json.JSONDecodeError:
            time.sleep(0.5)
    return json.loads(attempts_path.read_text())


def count_call(attempts_path, key, change=0):
    """The pair's model calls so far, after adding change. attempts.json is read afresh each time, so two
    runs on different models (2026-12-02: Claude and GPT in one, Wikimedia's Qwen in another) don't
    overwrite each other's counts. The new file is written beside it and renamed into place, so the other
    run never reads it half-written."""
    attempts = read_attempts(attempts_path)
    if change:
        attempts[key] = attempts.get(key, 0) + change
        partial = attempts_path.with_name(f'{attempts_path.name}.{os.getpid()}')
        partial.write_text(json.dumps(attempts, indent=1))
        os.replace(partial, attempts_path)
    return attempts.get(key, 0)


def generate(store, units, limit, models):
    done = 0
    attempts_path = store / 'attempts.json'
    limited = set()  # vendors that have hit a spend or usage limit in this run
    for unit, model in schedule(units, store):
        path = record_path(store, unit, model)
        key = str(unit['rev_id'])
        spec = gt.MODELS[model]
        if (models is not None and model not in models) or spec['vendor'] in limited:
            continue
        if not needs_generation(path, count_call(attempts_path, key)):
            continue
        if limit is not None and done >= limit:
            return
        try:
            wikitext = parent_wikitext(unit['from_rev_id'], store / 'parents')
        except Exception as error:  # not the model's doing; the pair waits for the next run
            print(f"PARENT UNAVAILABLE {unit['rev_id']}: {error}", file=sys.stderr)
            continue
        problem = passage_problem(unit, wikitext)
        if problem:
            print(f"SKIPPED {unit['rev_id']}: {problem}", file=sys.stderr)
            continue
        # Counted before the call, so a failed call and an unusable reply share the same budget.
        attempt = count_call(attempts_path, key, 1)
        web = spec.get('web', True)
        started = datetime.datetime.now(datetime.timezone.utc)
        try:
            prompt, extra = build_prompt(unit, wikitext)
            outputs, details = gt.RUNNERS[spec['runner']](model, [prompt], spec, web)
        except Exception as error:
            if USAGE_LIMIT.search(str(error)):
                # Not the pair's doing: give the call back, and leave the vendor's other pairs for
                # a later run rather than spending their attempts against the same limit.
                count_call(attempts_path, key, -1)
                limited.add(spec['vendor'])
                print(f"LIMIT {spec['vendor']} ({model} {unit['rev_id']}, not counted): {error}; "
                      f"no more {spec['vendor']} calls this run", file=sys.stderr)
                continue
            print(f"FAILED {model} {unit['rev_id']} (call {attempt}/{MAX_ATTEMPTS}): {error}", file=sys.stderr)
            continue
        record = {'model': model, **spec, 'condition': CONDITIONS[unit['factors']['edit_type']], 'tools': web,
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


def prompt_limit(spec):
    """The longest prompt, in characters, a model with a context_tokens limit can take while leaving
    REPLY_TOKENS for its reply; None without a limit. Wikitext ran 3.7 characters to a Qwen token on a
    sample prompt (2026-12-02); CHARS_PER_TOKEN is below that to leave a margin."""
    tokens = spec.get('context_tokens')
    return int((tokens - REPLY_TOKENS) * CHARS_PER_TOKEN) if tokens else None


def replace_models(store, units, old, new, overflow):
    """Hand the pairs scheduled for the old models that have no reply yet to the new model, in
    schedule.json; a pair whose prompt is longer than the new model can take goes to the overflow
    models in turn. Pairs that already have a reply keep their model, and the turns schedule() gives
    new units are unchanged. Run between generation runs. First used 2026-12-02, when the Gemini API's
    prepaid credits ran out: Wikimedia's Qwen took the Gemini pairs, and the GPT models the long ones."""
    path = store / 'schedule.json'
    assigned = json.loads(path.read_text())
    limit = prompt_limit(gt.MODELS[new])
    moved, turn = defaultdict(int), 0
    for unit in sorted(units, key=lambda u: u['rev_id']):
        key = str(unit['rev_id'])
        if assigned.get(key) not in old or record_path(store, unit, assigned[key]).exists():
            continue
        try:
            wikitext = parent_wikitext(unit['from_rev_id'], store / 'parents')
        except Exception as error:  # left as it was; a later --replace can move it
            print(f"PARENT UNAVAILABLE {unit['rev_id']}: {error}", file=sys.stderr)
            continue
        if passage_problem(unit, wikitext):  # skipped by every model anyway
            continue
        if limit is not None and len(build_prompt(unit, wikitext)[0]) > limit:
            assigned[key] = overflow[turn % len(overflow)]
            turn += 1
        else:
            assigned[key] = new
        moved[assigned[key]] += 1
    path.write_text(json.dumps(dict(sorted(assigned.items(), key=lambda item: int(item[0]))), indent=1))
    print(f'moved to: {dict(moved)}')


def clean_reply(reply):
    """The wikitext to apply: the longest fenced block if the reply has one, else the reply without a
    chat preamble or closing offer; either way without notes to the writer."""
    reply = reply.replace('\r\n', '\n')
    fenced = FENCE.findall(reply)
    lines = max(fenced, key=len).strip().split('\n') if fenced else reply.strip().split('\n')
    lines = [line for line in lines if not gt.NOTE_LINE.match(line.strip())]
    while lines and gt.PREAMBLE.match(lines[0].strip()):
        lines.pop(0)
    while lines and (not lines[-1].strip() or gt.CLOSING.match(lines[-1].strip())):
        lines.pop()
    return '\n'.join(lines).strip()


def prose_words(wikitext):
    """Lowercased prose words of wikitext or plain text, for comparing texts."""
    text = REF.sub(' ', wikitext)
    for _ in range(5):  # templates nest
        text = TEMPLATE.sub(' ', text)
    text = re.sub(r"'{2,}", '', LINK.sub(r'\1', text))
    return re.findall(r"[a-z0-9][a-z0-9'’-]*", text.lower())


def shingles(words):
    return {tuple(words[i:i + SHINGLE]) for i in range(len(words) - SHINGLE + 1)}


def copied_fraction(text, unit, wikitext):
    """Share of the reply's 8-word runs already in the parent article or in the student's edit. For
    an edit, the passage being revised doesn't count: keeping some of it is the task."""
    mine = shingles(prose_words(text))
    if not mine:
        return 0.0
    passage = shingles(prose_words('\n\n'.join(passages(unit))))
    existing = (shingles(prose_words(wikitext)) | shingles(prose_words(unit['plain_text']))) - passage
    return round(len(mine & existing) / len(mine), 3)


def reply_problem(text, record, unit, wikitext):
    """Why a cleaned reply can't be used, or None."""
    if not text:
        return 'empty reply'
    if REFUSAL.match(text):
        return 'refusal'
    requested = record.get('requested_words') or unit['word_count']
    if len(text.split()) > max(3 * requested, requested + 300):
        return 'far longer than asked'
    if copied_fraction(text, unit, wikitext) > COPY_LIMIT:
        return 'copied'
    return None


def splice(record, unit, wikitext, text):
    """The parent revision's wikitext with the AI's edit applied, or None if it can't be placed."""
    if record['human_factors']['edit_type'] == 'edit':
        if passage_problem(unit, wikitext):
            return None
        pieces = passages(unit)
        start = wikitext.index(pieces[0])
        end = wikitext.index(pieces[-1]) + len(pieces[-1])
        return wikitext[:start] + text + wikitext[end:]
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
            status = reply_problem(text, record, unit, wikitext) or passage_problem(unit, wikitext) or 'ok'
            proposed = splice(record, unit, wikitext, text) if status == 'ok' else None
            record['assembly'] = {'status': status}
            path.write_text(json.dumps(record, indent=1, ensure_ascii=False))
            counts[status] += 1
            if status != 'ok':
                continue
            row = {key: record.get(key) for key in ('model', 'vendor', 'tier', 'condition', 'pair_rev_id',
                                                     'from_rev_id', 'title', 'human_factors', 'section',
                                                     'new_section', 'requested_sentences', 'requested_words',
                                                     'raw_output', 'models_used', 'tools', 'web_searches',
                                                     'web_fetches', 'tool_version', 'generated_at', 'attempt')}
            # The prompt after the article, which the parent revision id recovers: whole articles
            # don't fit a unit's metadata. A blanked parent (926516535) leaves only the header before it.
            article = wikitext.strip() or '\n\n'
            row['prompt_task'] = record['prompt'].split(article, 1)[-1].strip()
            row['copied_fraction'] = copied_fraction(text, unit, wikitext)
            file.write(json.dumps({**row, 'reply_wikitext': text, 'proposed_wikitext': proposed,
                                   'partner_text': unit['plain_text']},
                                  ensure_ascii=False) + '\n')
    print(dict(counts))


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--units', type=Path, required=True, help='JSON list of the human sample units')
    parser.add_argument('--store', type=Path, required=True, help='directory of per-call JSON results')
    parser.add_argument('--models', help='comma-separated model keys to run (default: every scheduled model)')
    parser.add_argument('--limit', type=int, help='stop after this many new generations')
    parser.add_argument('--assemble', type=Path, help='write the proposed edits as JSON lines and exit')
    parser.add_argument('--replace', help='comma-separated models whose pairs without a reply go to --with, '
                                          'then exit')
    parser.add_argument('--with', dest='new_model', help='the model that takes the --replace pairs')
    parser.add_argument('--overflow', default='gpt-5.6-luna,gpt-6-astra',
                        help='models that take, in turn, --replace pairs too long for --with')
    args = parser.parse_args()
    units = json.loads(args.units.expanduser().read_text())
    store = args.store.expanduser()
    if args.assemble:
        assemble(store, units, args.assemble.expanduser())
    elif args.replace:
        replace_models(store, units, args.replace.split(','), args.new_model, args.overflow.split(','))
    else:
        generate(store, units, args.limit, args.models.split(',') if args.models else None)


if __name__ == '__main__':
    main()
