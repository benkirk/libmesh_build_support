# Developing libMesh against the stack

Maintained. The stack recipes install one libMesh release. This is the other
loop: edit a libMesh worktree, compile it against the stack's dependencies,
run its own tests, and hold a branch to the compatibility gate. It serves the
structured-mesh work, whose design lives on the libMesh fork in
`doc/structured_mesh/`.

Every tool is in `dev/` and prints its usage with `-h`.

| tool | does |
|---|---|
| `dev/stack` | the stack of branches: which issue, which base; worktrees; restack |
| `dev/libmesh` | the inner loop in the builder container |
| `dev/gate` | the compatibility gate for one branch, one configuration |
| `dev/compare` | example output and run time, branch against base |
| `dev/team` | starts the three role sessions; `dev/team tabs` shows them in Terminal.app |

## Once per machine

```sh
dev/stack init          # the exchange directory, outside every repository
dev/libmesh deps        # conda env and PETSc for PROFILE=master; no libMesh
dev/libmesh tools       # CppUnit, which the stack does not ship
```

`deps` builds into its own compose project (`lmdev`), never a root that
`make all` has finished: relocate and prune remove the compilers. Without
CppUnit libMesh builds no unit test.

Settings that differ per machine (the slot command, shared caches, where the
checkouts are) go in `local.conf` in the exchange directory;
`dev/exchange/local.conf.example` lists them.

## The inner loop

```sh
dev/stack start A1                     # branch and worktree on the right base
dev/libmesh -k A1 configure
dev/libmesh -k A1 build
dev/libmesh -k A1 test CartesianMesh   # unit tests matching a pattern
dev/libmesh -k A1 -n 4 test CartesianMesh
```

- `-c parmesh` selects `--enable-parmesh`; `-m "opt devel dbg"` the methods.
  The default is `replicated`, `devel`.
- Each worktree and configuration has its own build tree in the build-root
  volume. Nothing is installed into the stack. `configure` leaves a tree
  alone that is already configured the same way; `configure --force` redoes it.
- After adding a source file, a test or an example: run libMesh's
  `rebuild_*.sh` scripts, then `dev/libmesh -k A1 bootstrap`, then
  `configure` again. `git status` in the worktree then shows only the lists
  that gained a line.
- libMesh tracks `configure` and every `Makefile.in` in git. `bootstrap`
  reads from them which automake, autoconf and libtool wrote them, installs
  exactly those on first use, and fails if a tool was missing. Any other
  version rewrites all 150 generated files. On an untouched tree it leaves
  `git status` empty.
- The configure options are the stack recipe's own
  (`pkgs/libmesh/configure-args.sh`), less two: dependency tracking stays on,
  and `--enable-blocked-storage` stays off, as upstream's tests run. A source
  without libMesh PR 4699 does not compile with it. Add options with
  `LIBMESH_DEV_EXTRA`.
- On a laptop shared with other sessions, each verb that compiles or runs
  takes the machine's one slot first and frees it on exit.

## The gate

A branch passes when it changes existing files only where the design allows,
adds only American-spelled, present-tense prose, and breaks no test that
passes on the integration branch.

```sh
dev/gate --record-baseline     # once per integration-branch commit
dev/gate -k A1 --policy-only   # parts 1 and 2: seconds, no build
dev/gate -k A1                 # all three parts, replicated/devel
```

1. **Diff policy** (`dev/gate_lib.py`). A new file is unrestricted. A change
   to an existing file must be on the branch's row of `doc/structured_mesh/compatibility.md`, or
   generated (`configure`, `Makefile.in`, the header and source lists), or a
   build list (`configure.ac`, `tests/Makefile.am`, `examples/Makefile.am`),
   which may only gain lines. A change to an existing test or example fails.
2. **Prose** (`.github/scripts/check_prose.py --added-lines`). The rules this
   repository holds itself to, applied to what the branch adds.
3. **`make check`**, as a list of results, one line per test. libMesh uses
   automake's serial test driver, so the check programs are compiled in
   parallel and the tests then run serially; each result is read from the
   log with the directory it ran in. The gate fails on a test that passes in
   the baseline and fails or is missing now, and on a new test that does not
   pass. A test that fails in the baseline too is reported and does not
   fail: the rule is no new failures.

The report is printed and kept in the exchange directory. `test/gate-check.sh`
proves each rule on a synthetic repository, and runs in `checks.yml`.

## The full matrix, in CI

`dev/gate` is one cell. `.github/workflows/libmesh-gate.yml` runs all of
them: `replicated` and `parmesh` by `opt`, `devel` and `dbg` on x86-64, and
one aarch64 cell.

```sh
gh workflow run libmesh-gate.yml -f head=structured-mesh -f record_baseline=true
gh workflow run libmesh-gate.yml -f head=structured-mesh-a1-cartesian -f key=A1
```

- Dispatch once per pull-request head that is ready for review, not per
  commit: a run is seven jobs.
- Each job pulls the `devel` image that `ci` published for `PROFILE=master`
  at the dispatched commit of this repository and compiles libMesh alone.
  A commit `ci` has not built has no image, and the job says so.
- A gating run needs the baseline of its base commit, restored from the
  Actions cache by commit and cell. A cache entry unused for a week is
  evicted; record it again.
- Each phase is bounded by a `timeout` inside the job, below the job's own
  limit, so a slow phase fails with its log instead of being canceled
  without one.

## Before and after

For a branch that touches core classes, the claim "existing behavior is
unchanged" is measured:

```sh
dev/compare -k B1                              # a short fixed set of examples
dev/compare -k B1 adaptivity/adaptivity_ex3    # or named ones
```

Both trees are built `opt`; each example runs three times on one rank and
the best time is kept. Output must be identical once timing lines are
dropped; the time ratio is reported for a person to judge.

## A stack tarball of a branch

A client application consumes the stack as a tarball. To give it a branch:

```sh
make PROFILE=master LIBMESH_GIT_URL=https://github.com/benkirk/libmesh.git \
     LIBMESH_GIT_REF=<branch> DIST_DIR=/src/dist/<name> all
```

in a fresh compose project, as `README.md` describes. The recipe applies
`pkgs/libmesh/patches/0003` to `0005` (sending a distributed mesh out) to a
`1.9.0-pre` source, so the branch must not carry those changes itself.
