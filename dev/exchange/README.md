# The exchange directory

The three roles of the structured-mesh work (orchestrator, reviewer,
experiments) keep nothing in a session. They exchange requests and results as
files here, and each keeps a `now` file. A session that restarts reads these
and carries on.

| path | what |
|---|---|
| `LEDGER.md` | one line per request and its state |
| `requests/R-NN.md` | a request: who asks, what to run or review, on which commit, what answer is wanted |
| `results/R-NN/` | the answer: `RESULT.md` first, then logs and result lists |
| `results/review-NAME-SHA.md` | a review, named by the first head it read: findings, then the user's picks, then the re-check |
| `results/gate-KEY-SHA.md` | a gate report, written by `dev/gate` |
| `baseline/` | result lists of the integration branch, written by `dev/gate --record-baseline` |
| `state/ROLE.md` | that role's `now` file: what it is doing and what it waits on; finished work is taken out |
| `state/kickoff-ROLE.md` | the prompt that last started that role, written by `dev/team` |
| `local.conf` | machine-local settings for the `dev/` tools |
| `local.md` | machine-local and private notes: other projects, hosts, accounts |

## A request

`requests/R-NN.md`, numbered in order:

    # R-NN: one line saying what is wanted
    from: orchestrator | reviewer | user
    to:   experiments | reviewer
    commit: <branch> at <full sha>
    run:  the exact command, or the tool and its arguments; for a review, what to read
    want: the question the result must answer, and the form of the answer

The sender adds the ledger line with state `open`. The receiver sets
`started`, then `done` or `failed`.

## A result

`results/R-NN/RESULT.md` answers the `want` line first, in a sentence. Then:
the command as run, the commit as built, where it ran, how long it took, and
what was not verified. Numbers come with the file that holds them.

## States

`open`, `started`, `done`, `failed`, `withdrawn`. A `started` line whose
process is gone is `failed` with the reason, never silently reopened.

## Rules

- Git and the ledger are right; a `now` file that disagrees is corrected.
- Nothing private goes into a tracked file of any public repository. It goes
  in `local.md`.
- One build or MPI job at a time on the laptop: the `dev/` tools take the slot
  named in `local.conf`.
