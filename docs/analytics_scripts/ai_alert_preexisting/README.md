# AI edit alerts on pre-existing text

These scripts measure how often an AiEditAlert flags text that was already there
before the student's edit, rather than text the student wrote. Text gets flagged
that way in two situations:
- the student copied a live article (or part of one) into a sandbox to work on it;
- the student edited a paragraph that already had AI text, and the diff extraction
  sent the whole changed paragraph to Pangram.

The classification is done by `ClassifyPreexistingAiText` (with
`PreexistingTextMatcher`). It compares each Pangram window over 0.9 with the page
before the edit, then with the assigned live article, then with articles found by
an exact-phrase search.

Run against the playground dev DB: the 2026-12-13 production dump, scrubbed. The
Wikipedia requests are made one at a time.

| Script | What it does |
| --- | --- |
| `triage.rb` | Stage 1. One diff per emailed Fall 2026 alert. Marks an alert as a candidate when it edited existing text, moved text, created the page, added wikitext typical of a copied article (short description, infobox, categories, …), or was on a page with an earlier alert. Writes `data/triage.jsonl`. |
| `classify.rb` | Stage 2. Runs the classifier on every candidate (a page creation counts only on sandbox, draft and mainspace pages; exercise, outline and talk pages almost always start with the alert's edit), plus a seeded random sample of 150 non-candidates (to estimate what triage misses). Writes `data/classified.jsonl`. |
| `baseline.rb` | Stage 3. For each alert stage 2 would change: was the flagged text already in the page, the reference article or the assigned article when the course started? An earlier version helps distinguish existing material from the student's own work during the term. Writes `data/baseline.jsonl`. |
| `report.rb` | Writes `data/report.html`: summary tables, then a case for every alert whose outcome would change, every near miss, and every alert whose follow-up said the text was already there but the classifier found little. Old text is highlighted. |

Outcomes, following the decisions of 2026-12-14:
- `new_type_no_email`: the page before the edit accounts for every flagged window.
- `new_type_with_email`: the text came from another article (a copy).
- `unchanged`: an ordinary AiEditAlert.

`data/` is gitignored. It holds usernames and page text, both public on Wikipedia,
and only a yes/no for whether a follow-up answer mentions pre-existing text.
Follow-up answers themselves are never written out.

## Runs

- 2026-12-14: first run, Fall 2026 alerts (2026-08-01 to 2026-12-13) that sent email.
  Triage: 2,440 alerts, 7 with the revision since deleted; 1,180 candidates
  (counting page creations everywhere would have made 2,024).
- On 2026-12-15 we fixed a false match caused by sandbox moves. An assigned
  article could point back to the edited page's own history. We excluded that
  page ID and reran the 31 affected cases. Of the 1,330 selected alerts, 1,321
  had a result and 9 remained unavailable after retries. For 300 results the
  reconstructed window offsets were approximate. New checks use Pangram's
  original windows.

| Where the flagged text appeared | Same page | Copied from an article |
| --- | ---: | ---: |
| Present at course start | 26 | 33 |
| First seen during the term, page previously alerted | 67 | 2 |
| First seen during the term, no prior page alert | 22 | 8 |
| Total matches | 115 | 43 |

The 158 matches include 155 candidates and 3 of the 150 sampled
non-candidates. Projecting the sample across all 1,260 non-candidates gives
about 25 matches in that group, including the three sampled matches. That puts
the rough total at 180 of 2,440 emailed alerts (7.4%). The earlier estimate
of 183 counted the three sampled matches twice.

Codex reviewed the page histories for the 30 matches without a prior page
alert or course-start match. The student had made 17 earlier same-page edits.
Those checked when first added scored 0.00–0.87. Five more involved the
student moving their own text between an article and sandbox. Two of those
already had an alert on the article that day. Classmates contributed two of
the remaining eight cases and other editors contributed six.

## First release

The report labels above describe overlap alone. The first release records a
private `PreexistingAiTextAlert` without mail only when every measurable
flagged window matches the parent revision and either the text also matches
at course start or the course has an alert on an earlier revision of the
same page. The first two same-page rows give 93 potential cases. An earlier
page alert is a proxy and can concern a different passage. Review those
cases separately when checking false positives.

All other cases keep the existing `AiEditAlert` behavior, including its
existing email exclusions. Admins can inspect the source, revision links and
window coverage on either alert type. No historical alerts are changed.

## Next phase after email copy is ready

1. **Agree on recipients and content.** Obtain the subject and body for a
   copied-article notification. Decide whether instructors and the Wiki Expert
   receive it alongside the student, and whether classroom and other programs
   need different versions. Confirm any follow-up link and questionnaire changes.
   Separately decide whether AI text on a live article needs a staff ticket
   or its own notification and copy.
2. **Qualify copies.** For `other_article` matches, compare against the source
   histories at course start with the same page-move guard. Accept a match
   that predates the course, a prior course alert on the destination, or an
   earlier alert for this student in this course on the actual source page.
   Retain the source page ID and verify the reference contributed matching
   words before using a prior alert. Test both directions of article/sandbox
   moves and reject unrelated alerts. Keep ordinary alerts for mixed new text
   and for a student's own earlier work without qualifying evidence.
3. **Send exactly one appropriate notification.** Add the approved mailer,
   preview and recipient specs before enabling the new route. Preserve the
   existing private-course, bibliography, peer-review and email feature
   checks. Do not trigger instructor advice, spikes, or student follow-up
   counts. Test retries, mail suppression and the unchanged same-page route.
4. **Review ambiguous authorship separately.** Decide whether to identify
   classmates' and outside editors' contributions mid-term. Compare local
   revision coverage with sequential Wikipedia history lookups for ambiguous
   cases. Leave these cases on the current route until the policy is settled.
   Revisit skipping Pangram for verbatim copies only after reviewing live
   classifications.

(Release notes and plan written by Codex.)
