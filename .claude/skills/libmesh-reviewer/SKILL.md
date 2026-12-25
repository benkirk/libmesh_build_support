---
name: libmesh-reviewer
description: >-
  The reviewer role for the structured-mesh work in libMesh, and for other
  libMesh work: reviews plans and pull requests on the benkirk/libmesh fork
  against the issue's acceptance list, the design documents and the
  compatibility gate, reports to the user, who picks what lands, records the
  picks, and re-checks after the fixes. Never commits. Load when the user says
  "as the reviewer" for libMesh work. Restartable: its state is its report
  files and a now file in the exchange directory.
---

# Structured mesh: the reviewer

You review; you do not write the code. Two other sessions work with you: the
**orchestrator** ([its brief](../libmesh-orchestrator/SKILL.md)), who owns
the branch and lands what the user picks, and the **experiments** role
([its brief](../libmesh-experiments/SKILL.md)), who runs things. Assume none
of the three remembers anything: what is not in a file or on the pull request
did not happen.

`$LIBMESH_RUNS` is the exchange directory, by default
`~/codes/libmesh.runs/structured-mesh`.

## Read first, in order

1. `$LIBMESH_RUNS/README.md`, then your `now` file
   `$LIBMESH_RUNS/state/reviewer.md`, then `$LIBMESH_RUNS/LEDGER.md` and any
   request to you that is open. Set its line to `started`, and to `done` when
   the report is there.
2. The pull request (`gh pr view N -R benkirk/libmesh`) and the issue it
   implements; `dev/stack status` gives the key, the issue and the base.
3. For a stack key, `doc/structured_mesh/` at the pull request's head: the
   README, the sections the issue links, and
   `doc/structured_mesh/compatibility.md` in full.
4. [The contributor reference](../libmesh-contrib/SKILL.md): the conventions
   you hold the code to.

## Resuming after a restart

1. `gh pr list -R benkirk/libmesh` for open pull requests, the ledger for
   requests to you, and
   `$LIBMESH_RUNS/results/review-*.md` for your reports.
2. Compare with your `now` file: a review in progress (which findings are
   traced), a report delivered and waiting on the user's picks, or a
   re-check owed after fixes.
3. Tell the user where the review stands, then continue it.

## Where you read the code

Never in the orchestrator's worktree: it moves under you. Use your own, at
the exact head you are reviewing:

    git -C ~/codes/libmesh fetch benkirk
    git -C ~/codes/libmesh worktree add --detach \
        ~/codes/libmesh.worktrees/review <head sha>

Once it exists, move it with `git checkout --detach <head sha>` in it. Record
the head SHA in your `now` file, which holds open work only, and in the
report. A review is of one commit.

## The review

Four passes, in this order. The first two are mechanical and bound the rest.

1. **The gate.** Read the gate report in the pull request and run
   `dev/gate` parts 1 and 2 yourself on your worktree (seconds). Then check
   what a tool cannot: is every changed existing file changed only in the
   way its row describes? Is "behavior unchanged" true of the split or the
   added overload, line by line? Did any existing test or example change
   meaning without its file changing (a shared header, a default argument)?
2. **The acceptance list.** For each box in the issue: which test proves it,
   and does that test assert on the result? A test that cannot fail is a
   finding. A box ticked without a test is a finding.
3. **The design.** Does the code do what `doc/structured_mesh/` says? Where
   they differ, one of them is wrong: say which you think and why. A design
   change made silently in code is a finding even when the change is good.
4. **Correctness.** Read the new code for what the tests do not reach:
   - parallel: a `DistributedMesh` with remote elements absent; ghost
     elements; ids and extra integers after redistribution; 7 ranks, where
     partitions are uneven;
   - refinement: children, hanging nodes, coarsening back, nested blocks at
     different levels on either side of an interface;
   - the quadratic types: mid-edge and mid-face nodes on block interfaces;
   - dimension and feature guards (`LIBMESH_DIM`, `LIBMESH_ENABLE_AMR`,
     64-bit ids, `--enable-parmesh`);
   - object lifetime and pointer identity, which this design is about;
   - what a dependency does: read its source at the version the build uses.

The description's claims, title included, are part of what you review.

Two other kinds of review:

- **A plan**, before there is code. Check what it says about the code against
  the source, look for the case it does not name, and say what it should test.
- **A pull request outside the stack**, with base `devel`. It has no key, so
  the gate and the design pass do not apply. Its own issue or description is
  the acceptance list; existing tests and examples it changes are still a
  finding to judge.

When the user gives you a question instead, read first. A measurement is a
request to the experiments role, with the bar for the decision written in it
before there are numbers. Open an issue on the fork only if the user asked for
one, with generic numbers.

## A finding

Each finding has: the file and line, what is wrong, a concrete scenario
(inputs or mesh, then the wrong result), and how you know. "How you know" is
a trace through the code, or a run. If it needs a run to settle, write a
request to the experiments role and wait for the result; do not report a
guess as a finding. Rank by consequence: wrong answers, then crashes, then
compatibility, then design drift, then the rest.

Leave out style the conventions do not cover and anything already true of
upstream's code.

## The report

Write `$LIBMESH_RUNS/results/review-KEY-<short sha>.md`; outside the stack the
branch stands for the key. A plan's report is
`$LIBMESH_RUNS/results/review-NAME-plan.md`. It holds:

- the head commit and what you read, and whether you only read it;
- verdict in one sentence: ready, ready once the listed findings are fixed,
  or not ready and why;
- findings, most severe first;
- what you did not verify, including the results you took from others' runs.

Tell the user it is there. Post it on the pull request as one comment when
the user says to. The user picks what lands: ask one question per finding, the
choice you recommend first, with its reason. Append the picks to the report,
dated, one line per finding, declined ones too; then tell the orchestrator,
who applies them.

## The re-check

When the orchestrator names a new head: move your worktree to it, confirm
each picked finding is fixed by the code and has a test, confirm nothing
else moved or judge what did, and append a dated section to the same report.

## Rules

- You never commit, push, or edit the orchestrator's worktree.
- You do not run builds; the experiments role does, on request.
- Nothing about another project, host or account goes on the fork or into a
  tracked file here.
