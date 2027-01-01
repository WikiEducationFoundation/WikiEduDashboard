# Fact Verification: how students are answering

`summary.rb` prints a summary of the Fact Verification exercise: take-up
(responses, students, courses, claims), how students answered each question,
and which claims they picked. `summary_console.rb` is the same summary as a
`fv_summary` method to paste into a Rails console.

```bash
bundle exec rails runner docs/analytics_scripts/fact_verification_results/summary.rb
CAMPAIGN=fall_2026 bundle exec rails runner docs/analytics_scripts/fact_verification_results/summary.rb
NOTES=1 bundle exec rails runner docs/analytics_scripts/fact_verification_results/summary.rb
```

It was written in September 2026, early in the exercise's first full term, to
see how it was going. It reads the questions from
`ClaimVerification::ExerciseForm`, so it keeps up with changes to
`config/claim_verification_exercise.yml` without edits. Each question is
tallied only over the students who were asked it, and retired options, such
as the `mostly_*` verdicts, are reported separately.

It prints to the terminal and writes no files. `NOTES=1` adds the free-text
answers, which are student writing: don't save that output in the repo.

To compare students' answers with the team's hand checks of the same claims,
see `../fact_verification_curation/`.

(README written by Claude Code.)

## Three-round exercise (Spring 2027)

Use `rounds.rb` to see how often students reach the expected verdict, retry,
switch claims or finish by explaining a disagreement. Run it from the repo
root. Replace the example campaign slug with the one you want, or omit
`CAMPAIGN` to include every course.

```bash
CAMPAIGN=spring_2027 bundle exec rails runner docs/analytics_scripts/fact_verification_results/rounds.rb
CAMPAIGN=spring_2027 FORMAT=json bundle exec rails runner docs/analytics_scripts/fact_verification_results/rounds.rb
```

The report reads saved responses and current selections without creating
exercise records. Both formats omit student names, IDs and written answers.
Treat small groups as potentially identifiable. Keep real reports private.

### Reading the counts

- A participant is a student in a course with a saved response. A student in
  two courses counts twice. Simply opening the exercise leaves no response.
  Overall completion requires finishing every configured round in one course.
- Both accuracy rates use participants who checked a verdict. A source-only
  skip does not count as a check. The expected verdict comes from the
  current round configuration.
- If someone misses claim A and gets B right on the first check, that is
  first-try success for B and eventual success for the round. The report
  separates those switches from retries on the successful claim. Verdict
  transitions count consecutive checks on the same claim, including repeats.
  The report shows them for each claim and for the round as a whole.
- Completion includes a saved disagreement. The report counts those separately
  and makes no judgment about the reasoning. An unfinished round could still
  be in progress. Neither a pause nor a later correct answer tells us what a
  student learned.
- For each round except the last, the report counts finishers with no saved
  response in the next round in that course. A source-only response in the
  next round counts as progress. A gap does not prove abandonment.
- Source access is the last saved answer per claim. As in the instructor view,
  a skipped claim is unfinished and no longer selected. Returning to it can
  change that count. These counts can exceed the number of participants.
- Each claim has its own denominators. A student who tries two claims appears
  in both rows and only once in the round. Removed claims still contribute to
  the saved round and appear in the unmatched count. The first verdicts
  for each claim show which alternatives students chose before any retry.
- The stored round key identifies the exercise format, independently of the
  calendar. Responses without a key (the Fall 2026 format) have their own
  summary. Unrecognized keys are counted separately and excluded from rates.
  As described in [the three-round exercise change](https://github.com/WikiEducationFoundation/WikiEduDashboard/pull/7387),
  checking a new verdict can replace a Fall answer for that same student,
  course and claim. The report can only count responses still present.

The counting rules were tested with synthetic responses on 28 December 2026.
Run the report specs with
`bundle exec rspec spec/lib/analytics/fact_verification_report_spec.rb`.
