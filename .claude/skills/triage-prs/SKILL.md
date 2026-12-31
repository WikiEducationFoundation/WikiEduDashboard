---
name: triage-prs
description: Start a session that tidies the open pull request list - closes what is settled or superseded, makes sure every PR marked ready is viable for review, answers contributors who are waiting on us, and writes a worklist of reviews for fresh sessions. Use this skill when asked to triage PRs, go through the open or old PRs, see what needs review, or decide which PR to review next. To review a particular PR, use review-pr instead.
---

# Triage PRs

At the end of a triage session:

- every PR marked ready is up to date and worth reviewing;
- no contributor is waiting on an answer from us;
- every PR held up by a decision has that decision written down, with who can
  make it;
- `.claude/notes/pr-worklist.md` lists the reviews to do next, each in a fresh
  session.

Triage doesn't review code. When a PR needs a review, put it on the worklist.

**Only reading is done without asking.** Comments, closing, draft changes,
labels, issue edits and CI approvals all wait for the reviewer's approval, which
covers only the actions it names. Never merge: list what's ready and let the
reviewer do it.

---

## Phase 1: Gather

```bash
bin/triage-prs                 # every open PR, grouped by whose turn it is
bin/triage-prs --json 6896     # descriptions, comments and reviews for some of them
```

Also read `.claude/notes/pr-worklist.md` if it exists. Carry over its open
decisions and anything on it that still hasn't been reviewed.

The report's groups are a starting point. These need judgment:

- **Reply owed** goes by who spoke last. "I will" or "thanks" doesn't need an
  answer. A question does, even on a draft.
- **CI failing** may be a known flake or a problem on master. Look at the failed
  job before calling a PR unviable.
- **Author pushed after the review but left it as a draft** often means they
  forgot to mark it ready.

## Phase 2: Check that each PR is still worth doing

Do this **before asking an author to update anything**. A conflict is a poor
reason to ask for work on a PR whose approach is out of date. PRs also tend to
be left hanging because of an unanswered question of this kind, not because of
the code.

Answer six questions for each PR. A line is enough for a simple fix.

1. **Is the problem still real, and who asked for it?** Read the linked issue
   and its comments.
2. **Has the project changed in a way that affects the approach?** Look for
   merged PRs on the same issue, changes on master in the same files, and newer
   ways to get the same data or result.
3. **What do users see?** Nothing, an addition, or a change to something they
   rely on. Changed numbers, defaults and layouts count as the last.
4. **Who else needs a say?** Other Wiki Education staff, Programs & Events
   organizers, or whoever owns the related work.
5. **What has to follow the merge?** Backfills, migrations run separately, docs,
   the metrics glossary, announcements.
6. **Is one decision holding it up?** If so, write it as a question someone can
   answer.

Things that have been missed:

- **An open issue doesn't prove the work is still needed.** #6291 stayed open for
  six months after #6932 did what it asked for, and #6374 stayed open with it.
  Check merged PRs that mention the issue, including the reviewer's own.
- **A fix may never mention the issue.** #7091 fixed most of #6726 without
  linking it. Only the history of the changed file showed that.
- **An intentional difference can look like a bug.** `docs/metrics/` marks some
  as `status: intentional`. Check before calling a stat wrong.
- **Say how you know.** A claim from reading code is weaker than one from running
  it. Tell the reviewer, and the contributor, which it is.

## Phase 3: Sort every PR into one outcome

| Situation | Outcome |
|---|---|
| Fixed or replaced by merged work | Close, naming the PR that did it. Close the issue too if it's done |
| Good idea, not now | Close. Make sure an open issue holds the idea |
| Goal still wanted, approach out of date | Comment with the new direction, convert to draft |
| Someone has to decide something first | Decisions list. Add `blocked` if it will take a while |
| Ready, but has conflicts, failing CI or unanswered feedback | Comment with exactly what's needed, convert to draft |
| CI hasn't been allowed to run | Check the diff, then propose approving it (below) |
| Author asked something | Draft the answer |
| Two open PRs for one problem | Pick one here and explain on the other. Don't send both to review |
| Approved, nothing new since | List it as ready to merge |
| Ready and viable | Worklist |
| Author's turn, quiet for 30 days | Nudge (below) |
| Nudge deadline passed | Close |

**Stale PRs.** Being old is not a reason to close a PR. The clock runs only while
it's the author's turn, and never when we owe them a reply, on `blocked` PRs, or
on the team's own work in progress. After 30 quiet days, post a nudge that says
exactly what's left and gives a date 30 days ahead, worded so that the script can
find it:

> If there's no update by January 29, I'll close this, and you'd be welcome to
> open a new PR later.

**CI approval.** Approving a run executes the contributor's code. Read the diff
first, looking hardest at `.github/`, `bin/`, `Gemfile`, `package.json` and
anything else that runs during setup. After approval:

```bash
gh api "repos/WikiEducationFoundation/WikiEduDashboard/actions/runs?status=action_required&head_sha=<sha>" --jq '.workflow_runs[].id'
gh api -X POST repos/WikiEducationFoundation/WikiEduDashboard/actions/runs/<id>/approve
```

## Phase 4: Propose, then post

Work in batches the reviewer can take in at once: about ten PRs, starting with
the ones that are quickest to settle. For each PR give the proposed action, the
reason if the comment doesn't already say it, and the **full text** of the
comment. Put decisions for the reviewer in their own section, each with a
recommendation.

End with one question that names each action and PR. The reviewer may approve only
some of them. Do those, and list the rest as still waiting.

**Comments:**
- Short and plain. Lead with what is happening to the PR and why, naming the PR
  or issue that explains it.
- If we kept the contributor waiting, say sorry for that. Thank them for real
  work.
- When asking for changes, list everything that's left, so that one more push can
  finish it.
- If a "no" is the reviewer's own preference and not a factual reason, offer the
  link so they can write it themselves.
- Say so to the reviewer if a comment will notify a third person with an
  @mention.
- End with `(Comment written by <agent name>.)`.

**Posting:** check that nothing has changed on the PR since the draft was written,
post the comment before closing or converting, then confirm the final state.

```bash
gh pr comment <number> --body-file <file>
gh pr close <number>
gh pr ready <number> --undo    # convert to draft
```

Once a decision is made, record it on the PR or issue. Otherwise the next session
will ask again.

## Phase 5: Write the worklist

Replace `.claude/notes/pr-worklist.md` (git-ignored; never stage it):

```markdown
# PR worklist, YYYY-MM-DD

## Reviews

### 1. `/review-pr 7379`
Count site-wide stats on the wiki where edits were made (ArchieTyagi)
**Why next:** re-review; the author answered both requests on Dec 28.
**Context:** what a fresh session wouldn't find by reading the PR.

## Ready to merge

## Decisions

### #6896: Do we still want tabs, now that the card collapses?
**Who:** Sage, maybe the education hub team
**If yes:** ask the author to rebuild on the current component.
**If no:** close it, and leave #6877 open for another design.
```

- **Order:** security fixes and serious bugs, then re-reviews, then quick first
  reviews, then large ones. Within a group, the longest wait goes first. Put the
  reviewer's own PRs last unless something depends on them.
- **Context** is for what triage learned: answers to the six questions, related
  PRs, decisions already made. Don't summarize the diff.
- **Group PRs** as `/review-pr 7421 7430` only when they change the same feature
  or files, are all small, and could all merge.
- A PR with an open decision goes under Decisions. It moves to Reviews when the
  decision is made.

## Phase 6: Close out

Tell the reviewer, briefly: how many PRs are open now and how many were at the
start, what was done, what is waiting on them, and the first command to paste in
a fresh session.
