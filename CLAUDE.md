# CLAUDE.md

Working rules for agent sessions in this repository. Each section names the
document that holds the detail; read that document before changing what it
covers.

## What this repository is

Two things, sharing one toolchain:

- **The stack**: recipes that build a relocatable PETSc, Trilinos and libMesh
  tree and prove it relocates. `README.md`, `docs/DESIGN.md`,
  `docs/EXTENDING.md`, `docs/CI.md`.
- **The libMesh development loop**: tools in `dev/` that build a libMesh
  worktree against the stack's dependencies and hold it to a compatibility
  gate. `docs/LIBMESH-DEV.md`.

## The structured-mesh work

- The design is on the libMesh fork, `benkirk/libmesh`, in
  `doc/structured_mesh/` on the branch `structured-mesh`. Tracking issue 16;
  one issue per stacked pull request, keys A1 to B5 (`dev/stack status`).
- A session doing that work loads its role's skill and reads what the skill
  lists first. Nothing is kept in a session.
- `dev/team up [ISSUE | PR | HANDOFF-FILE]` starts the three role sessions.

## Skills

- `.claude/skills/libmesh-orchestrator/`, `libmesh-reviewer/`,
  `libmesh-experiments/`: the three roles ("as the orchestrator", "as the
  reviewer", "as the experiments role"). They exchange requests and results
  as files in the exchange directory, `~/codes/libmesh.runs/structured-mesh`.
- `.claude/skills/libmesh-contrib/`: how to change libMesh so its build sees
  the change, and the conventions.

## Rules

- **This repository and the libMesh fork are public.** Nothing about another
  project, host, account or person goes into a tracked file, a commit
  message, an issue or a pull request. Machine-local and private facts live
  in the exchange directory.
- **Assert on the artifact, not on the tool.** A check reads what was built
  or what the diff contains; a tool's exit status alone is not evidence.
- **Prose**: American spelling, and comments that say what is true now.
  `.github/scripts/check_prose.py` enforces both, and line budgets.
- **Docs**: terse, each fact in one document, within its budget.
- **Git**: branch from `main`; stage explicit paths; a few substantial pull
  requests, each a commit series; push and open a pull request when the work
  is verified locally. Never merge unless the user asks.
- **The laptop runs one build or MPI job at a time**, across every session.
  The `dev/` tools take the slot; anything else takes it by hand.
- **CI is shared** (20 concurrent jobs across projects). Do not poll a run
  green; a canceled job keeps no log, so limits are set inside the job.
