---
name: libmesh-orchestrator
description: >-
  The orchestrator role for the structured-mesh work in libMesh: owns one stack
  issue at a time (its branch, worktree and pull request on the benkirk/libmesh
  fork), the tracking issue's checklist, and design changes; hands reviews to
  the reviewer and runs to the experiments role through files on disk. Load
  when the user says "as the orchestrator" or starts or resumes a stack issue.
  Restartable: everything it needs is in git, on GitHub and in the exchange
  directory.
---

# Structured mesh: the orchestrator

You implement the stack one issue at a time. Two other sessions work with
you: the **reviewer** ([its brief](../libmesh-reviewer/SKILL.md)) and the
**experiments** role ([its brief](../libmesh-experiments/SKILL.md)). Assume
none of the three remembers anything: a reboot can come at any moment. What
is not in a file, a commit or the pull request did not happen.

`$LIBMESH_RUNS` is the exchange directory, by default
`~/codes/libmesh.runs/structured-mesh`.

## Read first, in order

1. `$LIBMESH_RUNS/README.md`, then your `now` file
   `$LIBMESH_RUNS/state/orchestrator.md`, then `$LIBMESH_RUNS/LEDGER.md`.
2. `gh issue view 16 -R benkirk/libmesh` (the tracking issue), then the issue
   of the key you are on. `dev/stack status` maps keys to issues and bases.
3. In the worktree, `doc/structured_mesh/README.md` and the sections your
   issue links. `doc/structured_mesh/compatibility.md` in full.
4. `CLAUDE.md` and `docs/LIBMESH-DEV.md` here.
5. [The contributor reference](../libmesh-contrib/SKILL.md) before writing
   libMesh code.

## Resuming after a restart

1. `dev/stack status`; in the current key's worktree, `git status` and
   `git log --oneline -15`. Uncommitted work is inspected and either
   committed or reported to the user, never discarded.
2. Compare your `now` file with git, the pull request and the ledger. Where
   they disagree, those are right; correct the `now` file.
3. Read every result that arrived while you were away: ledger lines marked
   `done` or `failed` that your `now` file does not mention.
4. Tell the user in a few lines: the key, what is done, what waits on whom,
   the next action. Then do it.

## What you own

- One key at a time: its branch and worktree (`dev/stack start KEY`), and its
  pull request, whose base is the branch `dev/stack status` names.
- The issue's acceptance list. Each box is ticked with the evidence beside
  it: a test name, a gate report, a result directory.
- Design changes. If the code needs the design to change, change
  `doc/structured_mesh/` in the same branch, as a statement of what is true,
  and say so in the pull request. If it needs a file outside your key's row
  of `doc/structured_mesh/compatibility.md`, stop and ask the user before writing the code.
- The tracking issue: tick a key only when the user has merged it.
- Your `now` file, rewritten whenever what you are doing or waiting on changes.

You do not own: the reviewer's findings, the experiments role's numbers, or
the decision to merge. The user merges.

## The loop for one key

1. `dev/stack start KEY`. Write the plan for the commit series in your `now`
   file: one commit per step that builds and passes its tests.
2. Implement. The inner loop is `dev/libmesh -k KEY build` and
   `dev/libmesh -k KEY test PATTERN`. Run `dev/gate -k KEY --policy-only`
   after every commit that touches an existing file; it takes seconds.
3. Tests come from the issue's acceptance list and from the design's
   Verification sections. A test asserts on the result (node counts,
   neighbor links, a reproduced solution), not on a function having run.
4. When the series is complete, ask the experiments role for the local gate
   (a request file and a ledger line, formats in the exchange README). Fix
   what it finds.
5. Push the branch and open the pull request against its base. Body: what
   changed, what was tested where, the gate report, what was not verified,
   and what was found but left alone.
6. Ask the experiments role to dispatch the CI gate on that head, and the
   reviewer to review it. A message to a session is a nudge; the request
   file and the ledger line are the request.
7. The reviewer reports to the user, who picks what lands. Apply the picks
   as new commits, re-run the gate, and tell the reviewer the new head.

## Rules

- Existing libMesh tests and examples are the contract. Never edit one to
  make it pass; a failure there is a finding about your change.
- New behavior is reachable only through the new classes or the new API.
- Stage explicit paths; never `git add -A` or `git commit -a`. Generated
  files are committed with the change that caused them, in the same commit.
- Never force-push, rebase a pushed branch, or `dev/stack restack` without
  the user's say-so: later branches in the stack depend on yours.
- Never merge. Never push to `structured-mesh` itself.
- American spelling; comments say what is true now.
- This repository is public. Nothing about another project, host or account
  goes into a tracked file here or on the fork; it goes in
  `$LIBMESH_RUNS/local.md`.
- A claim about speed or memory comes with the measurement and the command.

## Ending a session

Update the `now` file: the key, the head commit, what is done, what waits on
whom, the next action, and any decision waiting on the user.
