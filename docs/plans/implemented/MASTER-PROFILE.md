# Plan: a third profile, `master`: libMesh master, PETSc 3.26.2, Trilinos 16-2-2

**Status: implemented.** The profile is `profiles/master.mk`; the source refs are in
`lib/build_common.sh` and `relocate/validate.sh`; CI is in `ci.yml`, `stack.yml` and
`extended.yml`. One thing the plan did not expect: libMesh `master` needed a patch. See
**Evidence** at the end. **What follows is the plan as written before the work.**

## Context

CI builds two bundles today: `default` (PETSc 3.20.5 / libMesh 1.7.9 / Trilinos
14-4-0) and `bleeding` (3.23.7 / 1.8.4 / 16-1-0). We want a third that is newer than
both, built from libMesh's `master` branch. `master` publishes no release tarball, so
this is the first profile that builds from git by default. That mode exists
(`LIBMESH_SOURCE=git`), but today only a weekly job uses it, at v1.7.9.

Decided with the user: pin a `master` commit and add a weekly job on the live tip;
Trilinos 16-2-2; build on every PR, non-blocking.

## Step 0: land PR 34

It is open, mergeable, and 27/27 checks pass at a6fdfb4. Squash-merge it, as #25-#33
were (`gh pr merge 34 --squash --match-head-commit a6fdfb4…`), then fast-forward local
`main` and branch `master-profile` from it. Keep the `source-patches` branch, because
FIN-S refers to a6fdfb4. Check that the post-merge `ci.yml` run on `main` is green; it
publishes the devel images.

## The set

| package | version | why |
|---|---|---|
| libMesh | `master` @ `786737b63dafe6d2e0512dcd9d558eeffc593847` (2026-12-16, 1.9.0-pre) | upstream CI passed on it, apart from jobs marked allowed-to-fail or intermittent. It contains 57fe09ff3 |
| PETSc | 3.26.2 | the newest release, and the one MOOSE pins beside a libMesh commit 87 commits behind this one |
| Trilinos | 16-2-2, Kokkos `auto`, OpenMP `on` | the newest release line with Epetra and Pliris (17 removed both). Same knobs as `bleeding` |

The profile is named `master`, after the branch. libMesh also has a `devel` branch,
which is ahead of `master`, so calling it `devel` would mislead.

## Findings that shape the work

1. **CI would silently override the profile's source mode.** `stack.yml` always passes
   `-e LIBMESH_SOURCE=tarball`, and an environment variable beats a profile's `?=`.
   The build would then ask for a 1.9.0-pre tarball that does not exist.
2. **The aarch64 lock's automake is too old.** It pins 1.17 and master's `./bootstrap`
   wants 1.18.1 or newer, so it would quietly build its own vendored autotools.
   conda-forge has 1.19 and 1.20. linux-64 has no lock and solves fresh.
3. **The patch step needs no change.** Patch 0001 lists only 1.7.9 and 1.8.4, so it is
   skipped here. `sync_amr` still runs, and tests upstream's own version of the fix.
4. **libMesh's new Kokkos support stays off.** It is enabled only by `--with-kokkos`,
   so it cannot race the Trilinos build that installs Kokkos. Not enabled in this PR.
5. **Expected to work unchanged:** `--with-xdr-include` is still there; NetCDF still
   defaults to `netcdf-c-4.6.2`, which the recipe's glob finds; C++17 is still the
   standard; Netgen already ships in `bleeding`.

## Changes

- **`profiles/master.mk` (new):** the three pins, `LIBMESH_VERSION ?= 1.9.0-pre`,
  `LIBMESH_SOURCE ?= git`, `LIBMESH_GIT_REF ?= <full sha>`, the Trilinos knobs, and how
  to bump the pin.
- **`.github/workflows/stack.yml`:**
  - `libmesh_source` defaults to empty, meaning "the profile decides". The three
    `docker compose run` calls pass `-e LIBMESH_SOURCE` only when it is set.
  - A new `libmesh_git_ref` input works the same way.
  - Artifact names change only when an input is set, so existing names do not move. The
    tip job's name includes its ref.
- **`.github/workflows/ci.yml`:** add `master` to the profile matrix. The existing
  expressions already give non-default profiles two verify bases and `experimental`.
- **`.github/workflows/extended.yml`:** a weekly `libmesh-master-tip` job on both
  platforms with `profile: master`, `libmesh_git_ref: master`, experimental; also
  selectable through `only`.
- **`conda/lock/linux-aarch64-openblas-mpich-hdf5ser.lock`:** change the automake line
  only (1.17 to 1.20), plus any dependency that forces. A full refresh would move every
  package in the shipped bundles. automake is pruned from the artifact. `SHA_CONDA`
  moves, so the builder images are republished.
- **`pkgs/libmesh/build.sh`:** in git mode, stop if `./bootstrap` fell back to building
  its own autotools. Its output is cut to 40 lines, so nobody would see it happen. Any
  other recipe change must come from a measured failure, and probe the source rather
  than compare versions, as the XDR and HDF5 blocks do.
- **Provenance:** "1.9.0-pre" does not identify a commit. `fetch_git`
  (`lib/build_common.sh`) records URL, ref and resolved commit in
  `$STACK/etc/source-refs/<pkg>`. `relocate/validate.sh` adds them to
  `etc/stack-manifest.json` as `source_refs` (`{}` for tarball builds), and
  `stack.yml`'s summary gets a row.
- **`mk/stages.mk`:** `print-config` shows libMesh's source mode and ref.
- **Docs:** `profiles/README.md`, `README.md`, `docs/CI.md`, `docs/DESIGN.md`, and
  `docs/plans/MASTER-PROFILE.md` (this plan, moved to `implemented/` with Evidence).

## Commit series (one PR)

1. the plan
2. source refs in the manifest, and the bootstrap check
3. the automake lock line
4. the profile, plus whatever recipe changes the local build proves necessary
5. CI: `stack.yml` inputs, the `ci.yml` matrix, the weekly tip job
6. docs and evidence

Approving this plan covers merging PR 34, pushing `master-profile`, and opening its PR.
It does not cover merging that new PR.

## Verification

1. **Cheap checks first, in parallel:** `bash -n`, `shellcheck`, `actionlint`,
   `test/patch-check.sh`, `make -n all` for all three profiles, the doc link check.
   `make PROFILE=master print-config` must show git and the pinned SHA.
2. **Riskiest parts early:** on local aarch64, in the builder image, build PETSc 3.26.2
   and Trilinos 16-2-2 at the same time, then libMesh. PETSc is the likeliest to fail:
   its hypre, SuiteSparse and ScaLAPACK downloads are all newer than `bleeding`'s.
3. **Full local `PROFILE=master make all`** through distcheck and the installer check, in
   its own compose project and its own `DIST_DIR`, because the tarball name does not
   include the profile and would overwrite FIN-S's in `dist/`. Expect:
   - `introduction_ex4`, `sync_amr` (256/256 and 3/3) and `trilinos_smoke` pass in place
     and relocated, serial and on 4 ranks;
   - validate reports 0 failures, including the ISA baseline;
   - the manifest shows the pinned commit in `source_refs` and no source patches.
4. **`default` and `bleeding` must not move:** CI builds both on both platforms. Compare
   their artifact file lists with run 47603104775's (which expire 2026-12-20); on
   aarch64, only additions from this PR may differ. linux-64 re-solves conda, so
   differences there need explaining, not zero.
5. **CI on the PR:** watch until all three profiles report on both platforms. Dispatch
   `extended.yml` with `only=libmesh-master-tip` on the branch once, to prove the tip job.

## Risks and limits

- If PETSc 3.26.2 fails for a reason a recipe flag cannot fix, fall back to the newest
  3.25.x and record why.
- `master` pulls nine top-level submodules (Eigen's from gitlab.com), which are not
  cached. A network failure there fails this profile's build only.
- x86-64 is tested only in CI. FIN-S against this bundle is not tested here; its API may
  need changes for 1.9.
- Not changed: every profile's tarball has the same filename, so two profiles built into
  one `dist/` overwrite each other. Worth its own PR.

## Evidence

`linux-aarch64`, native Docker, fresh build root, at 6c8e1b7: `PROFILE=master make all`
exit 0 through `distcheck` and `installer-check`.

**PETSc 3.26.2 and Trilinos 16-2-2 built with their recipes unchanged.** libMesh did not.
`PetscMatrix::init()` does not compile with `--enable-blocked-storage`, which this recipe
has passed since v0:

```
petsc_matrix.C:228:7: error: 'blocksize' was not declared in this scope
```

The function was split in two upstream and the blocked branch was left without its
variable. With asserts live there are two more errors, `n_nz` and `n_oz`, in the other
half. `devel` at 7c585c5fb5 has the same code. Dropping the flag would have removed a
feature the other two bundles have, so the fix is a local patch,
`pkgs/libmesh/patches/0002-PetscMatrix-init-with-blocked-storage.patch`, for 1.9.0-pre
only. Checked three ways:

- the library compiles, and so does that file with asserts live (3 errors without it);
- a block-size-2 matrix made through the repaired `init()` is `seqbaij` in serial and
  `mpibaij` on 4 ranks, with the right block size and norm. A one-off, not in the suite;
- when upstream fixes it, the patch step will stop the build and say so. The weekly tip
  job should be the first to see that.

| | `bleeding` | `master` |
|---|---|---|
| tarball | 139.2 MB | 149.3 MB |
| ELF objects validated | 349 | 353, 0 failures, all within `armv8.1-a` |
| new libraries | | `libkokkosalgorithms`, `libkokkoskernels`, hypre 3.2.0 for 2.32.0 |

The local tarball also holds `site-demo`, from this checkout's untracked `site/`; CI's
does not. `introduction_ex4`, `trilinos_smoke` and `sync_amr` (256/256 elements, 3/3
levels, 12 runs) pass in place, relocated, and from the installer. Patch 0001 was skipped
as not for 1.9.0-pre, so `sync_amr` passing here tests upstream's own version of it.

The manifest names what was built:

```
"source_refs": {"libmesh": {"commit": "786737b63dafe6d2e0512dcd9d558eeffc593847", ...}}
```

**The first run of the tip job found a bug in `fetch_git`**: given a branch that is not
the repository's default one, `git checkout --detach` fails, because the clone has no
such local branch. It now resolves the ref to a commit in the mirror first. Checked with
the default branch, another branch, an annotated tag, a SHA and a name that does not exist.

**Not verified here:** x86-64 (CI only); FIN-S against this bundle.

**Found, not changed:**

- `git_sha` is null in the manifest of every CI-built tarball checked (four, run
  47603104775), though not in local ones. git refuses a checkout owned by another user,
  which is what the container sees in CI, and `validate.sh` swallows the error. Passing
  `-c safe.directory=` on that one call fixes a reproduction of it.
- Every profile's tarball has the same filename.
