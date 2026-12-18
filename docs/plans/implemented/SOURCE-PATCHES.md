# Plan: a per-package source-patch step, and libMesh's `BoundaryInfo::sync` fix as its first patch

**Status: implemented.** `apply_patches` and its linter are in
`lib/patches.sh`, wired in through `declare_pkg`/`PKG_RULE` (`PKG_PATCHES`, and
patches as stamp prerequisites). The first patch is
`pkgs/libmesh/patches/0001-…`. The manifest field is in `relocate/validate.sh`.
The tests are `test/patch-check.sh` (`checks.yml`) and `test/smoke/sync_amr.C`
(`test/run.sh`). The contract is in `docs/EXTENDING.md`, and the `git apply`
trap is in `docs/DESIGN.md`. Measured results are in **Evidence** at the end.

Kept as the record of the design and why it was cut this way. **What follows
is the plan as written before the work**, in the future tense.

## Context

FIN-S found that `BoundaryInfo::sync(boundary_mesh)` aborts on any locally
refined mesh. In serial it dies on "which_child_am_i() was called with a
non-child!" (dbg) or with heap corruption (opt). In parallel the heap is
corrupted. As a result FIN-S gets 25 of 26 regressions, the miss being
`test/comp_ns/2d/subsonic_cylinder_refined`. The fix, libMesh 57fe09ff3 (Roy
Stogner, 2025-05-29, PR #4182), is only on `devel`. It is in neither 1.7.9
(`default`) nor 1.8.4 (`bleeding`). This repo cannot change upstream source
today: `fetch_src`, (bootstrap), configure. So the work is two parts: a
general per-package, per-version patch step, and this fix as its first patch.

Measured before implementing:

- `git format-patch -1` of 57fe09ff3, 4d53e4c6e and 9146833f8 each applies
  with `git apply` to `src/mesh/boundary_info.C` at v1.7.9 (tag 42d674e3) and
  at v1.8.4 (ab7be96a). Hunks move by line offsets only (−233/−594 lines on
  1.7.9, −34/−35 on 1.8.4) and nothing needs fuzz.
- The kickoff reproducer, built against the last published unpatched `devel`
  images (aarch64 `f7374b3` for 1.7.9, `bleeding-109207f` for 1.8.4), dies on
  both versions. Serial exits 134 on `malloc(): invalid size (unsorted)`, and 4
  ranks exit on signal 6 after `malloc(): corrupted top size`.
- In those same images, compiling the 0001-patched `boundary_info.C` into the
  test binary makes it pass on both versions, serial and on 4 ranks. ELF
  interposition overrides the library's copy, so no rebuild is needed for this
  check. The boundary mesh then has 256 active elements against the 256
  boundary sides counted on the interior, and 3 levels against 3.

## Part 1: the patch step

1. **Layout.** Patches live at `pkgs/<pkg>/patches/NNNN-<slug>.patch`. They are
   applied in lexical order, after `fetch_src` and before bootstrap and
   configure. There are no per-version directories. A patch names the versions
   it is for in its own header, so one file serves 1.7.9 and 1.8.4, and
   retiring it from one version is a one-word edit. Ranges are rejected,
   because a range claims versions nobody built. `site/` packages get the step
   unchanged.
2. **Provenance header.** DEP-3-style fields come first, then the verbatim
   `git format-patch -1 <sha>` output. `git apply` ignores everything before
   the first `diff --git`.
   ```
   Description: <one line>, then indented continuation lines with the reason
   Origin: upstream, <commit URL>          (or: local)
   Applied-Upstream: <where it landed; which releases lack it>
   Applies-To: 1.7.9 1.8.4
   Adapted: no | <what changed to make it apply, and why>
   ```
   Author, date and subject come from the format-patch block. A patch missing
   `Description`, `Origin`, `Applies-To` or `Adapted` is refused, both at build
   time and in the fast gate.
3. **Patches are applied with `git apply`, not `patch`.** The builder image is
   guaranteed to have git and not `patch`. `git apply` is atomic per patch,
   leaving no partial tree and no `.rej`, and it never uses fuzz. It has one
   trap. Run inside a subdirectory of some other repository, which is the case
   for the default `BUILD_ROOT=$(CURDIR)/_root` under this checkout, it
   silently skips paths outside the cwd. So `GIT_CEILING_DIRECTORIES` is set
   to the source tree's parent. A tarball tree then counts as "not a
   repository", and a git checkout still finds its own `.git`.
4. **Failure.** Each selected patch gets `git apply --check`, then
   `git apply`. A patch that does not apply stops the build, and the message
   names the patch, the package and the version.
5. **Retirement.** If the forward check fails and `git apply -R --check`
   succeeds, the source already has the change. The build stops with "<pkg>
   <ver> already contains NNNN; drop <ver> from Applies-To", so a pin bump onto
   a release carrying the fix cannot pass silently. `<PKG>_PATCHES=no` reaches
   the recipe as `PKG_PATCHES`, wired through `declare_pkg` and `PKG_RULE`
   like `PKG_SOURCE`, and builds a source as-is. That is the escape hatch for
   `LIBMESH_GIT_REF=devel`, where `PKG_VERSION` still says 1.7.9.
6. **Both source modes.** The order is fetch, patch, bootstrap. Git mode
   always bootstraps after patching. `apply_patches` sets
   `PATCHED_BUILD_INPUTS=yes` when a patch touches `configure.ac`,
   `Makefile.am`, `*.m4` or similar, and the libMesh recipe then runs its
   bootstrap in tarball mode too. A patch that touches only `.C`/`.h` files,
   like today's, leaves the tarball path as it is.
7. **Traceability.** Applied patches are copied to `$STACK/etc/patches/<pkg>/`.
   They are new files, so the A10 manifest trap records them and prune leaves
   them alone. `relocate/validate.sh` adds
   `source_patches: {<pkg>: [{file, origin, sha256}]}` to
   `etc/stack-manifest.json`, and `stack.yml`'s build summary gets a `patches`
   row.
8. **Stamps.** `mk/pkg.mk`'s rule gains the package's `patches/*.patch` as
   prerequisites, so adding a patch rebuilds the package. Without them the
   rebuild would be a silent no-op. The rebuild then meets A30 the same way a
   recipe edit does. `inputs-sha.sh` already hashes `pkgs/`.
9. **Profiles.** The header reads `Applies-To: 1.7.9 1.8.4`. `stable` (1.7.1,
   never built) is left unlisted, because listing it would claim a build
   nobody ran.

The code goes in `lib/patches.sh`, sourced by `lib/build_common.sh`. It is also
usable standalone as a linter, which `build_common.sh` cannot be because it
installs a trap and requires `$STACK`.

## Part 2: the libMesh patch

One patch ships: **`0001` = 57fe09ff3, unchanged.** Before it, the side loop in
`add_elements` and `_find_id_maps` matched a child's side index against its
*top parent's* boundary sides. So an interior child side whose index equals a
boundary side of the top parent was copied into the boundary mesh. That side's
"parent" shares no vertex with it, which means `add_child(new_elem, 3)` on an
EDGE2 with two child slots. In dbg that hits the `which_child_am_i` assert; in
opt it is an out-of-range write. 57fe09ff3 asks `boundary_ids(elem, s, …)`
instead, which checks `is_child_on_side`. 1.7.9 already has that function in
that form, so 0001 stands alone.

The follow-ups are not needed:

- **4d53e4c6e** copies the interior element's refinement flags onto each new
  boundary element. The alternative it replaces marks the side parent INACTIVE
  when a child attaches. For a replicated mesh synced after refinement, both
  give the same `active()` partition, because every boundary-mesh parent gets
  children. The only visible difference is that active elements would carry
  `JUST_REFINED` instead of `DO_NOTHING`, a behavior change nobody here needs.
  The test asserts the active-element and level counts with 0001 alone.
- **9146833f8** acts only on `remote_elem` children, which exist only on a
  distributed interior mesh, and `sync()` serializes first whenever the
  boundary mesh is serial. Refined sync of a *distributed* mesh also needs
  851807b3f, 022f3beb0 and the new `MeshBase::interior_mesh()` API, which is a
  public-header change and not a patch-sized backport. That gap is recorded as
  found and not changed.

## The tests

- **`sync_amr`.** `test/smoke/sync_amr.C` is the reproducer with one added
  check before it prints "sync OK": the active-element and level counts above.
  It is built by `test/smoke/Makefile` exactly like `introduction_ex4`, and
  installed to `$STACK/libexec`. So it ships in the tarball and runs in place,
  in `distcheck`, and on every verify base image. `test/run.sh` runs it serial
  and on `SMOKE_RANKS`, requiring exit 0 and the `sync OK` line.
- **`test/patch-check.sh`.** This is a fast gate in `checks.yml` that needs
  only git. On a synthetic tree it checks that a patch:
  - applies;
  - is skipped for an unlisted version;
  - is refused as "already contains" on a second application;
  - is refused on corrupted context;
  - is refused when a header field is missing;
  - sets `PATCHED_BUILD_INPUTS` for a `Makefile.am` hunk.

  It also lints every `pkgs/*/patches/*.patch`.

## Verification

1. The unpatched half is above. It used published images rather than a
   `LIBMESH_PATCHES=no` build, because the libMesh source is the same.
2. The fast gate runs locally: `bash -n`, `shellcheck --severity=warning`,
   `test/patch-check.sh`, `make -n all`, `check-md-links.py`.
3. Three aarch64 `make all` runs through `distcheck` go in parallel compose
   projects, from fresh build roots: `default` tarball (which lands in `dist/`
   for FIN-S), `bleeding` tarball, and `default` with `LIBMESH_SOURCE=git`.
   Each must show 0001 applied, `sync OK` in place and relocated, and
   `source_patches` in the manifest. All existing assertions must pass
   unchanged.
4. A PR against `main` then runs CI: both profiles on both platforms.

**Not verified:**

- x86-64 locally (it runs in CI only; never under Rosetta).
- The tarball-mode re-bootstrap. Only its detection is tested.
- libMesh's own cppunit test 81b178d88, because cppunit is not in the stack.
- Distributed-mesh refined sync.
- `stable`.

## Evidence

Measured 2026-12-05 on Apple Silicon (linux-aarch64, native), at 6abd6b1.

**Unpatched.** The published `devel` images carry stock 1.7.9 (`f7374b3`) and
stock 1.8.4 (`bleeding-109207f`). Against them the reproducer exits 134 serial
on `malloc(): invalid size (unsorted)`, and on 4 ranks it ends in signal 6
after `malloc(): corrupted top size`. That is opt-mode heap corruption, not
the dbg assert. The new `test/run.sh`, run in place in the 1.7.9 image, passes
everything up to `--- sync_amr serial` and fails there.

**The step, without building.** `test/patch-check.sh` passes all eight cases.
With `GIT_CEILING_DIRECTORIES` removed, its first case fails: `git apply`
reports success and leaves the file unchanged, because the scratch tree sits
inside another repository. That is the trap DESIGN.md now records.

**Full builds.** Three `make all` runs went in parallel compose projects, each
with a fresh build root, through `distcheck` and `installer-check`:

| build | patch step (from `libmesh.log`) | `sync_amr` | `make all` |
|---|---|---|---|
| `default`, tarball | 0001 applied to 1.7.9 | 256/256 active, 3/3 levels in all 12 runs: serial and 4 ranks; in place, post-relocate, distcheck, installer-check | exit 0, 30.4 min |
| `default`, `LIBMESH_SOURCE=git` | v1.7.9 checked out at 7517356a5d, 0001 applied, then `./bootstrap` | same | exit 0, 31.4 min |
| `bleeding`, tarball | 0001 applied to 1.8.4 | same | exit 0, 32.3 min |

Times are wall clock with all three running at once. Each manifest records
0001 against its own version. Every validate reported 0 failures. Its warnings are the standing advisories:
pre-slim residue, CPUID dispatch and the UCX GPU plugins. The default tarball
(`e2877807…`, 129 MB) records the patch in its manifest:

```
"source_patches": {"libmesh": [{"file": "0001-Fix-BoundaryInfo-sync-with-refined-meshes.patch",
  "origin": "upstream, https://github.com/libMesh/libmesh/commit/57fe09ff38deac383541fa952f4f2d0e492f3261",
  "sha256": "39dd6740…"}]}
```

It also ships `etc/patches/libmesh/0001-….patch` and `libexec/sync_amr`.

**Not verified:**

- x86-64. CI covers it; Rosetta was not used.
- The tarball re-bootstrap after a build-system patch. Detection is tested; the
  `./bootstrap` branch is not, because no shipped patch needs it.
- libMesh's own cppunit test (81b178d88).
- Refined sync of a `DistributedMesh`.
- `stable`.
- FIN-S's 26/26, which belongs to the FIN-S session, against this `dist/` tarball.

**Found, not changed:** `.github/scripts/inputs-sha.sh` hashes `pkgs`,
`wrappers`, `mk`, `profiles`, `hooks` and `Makefile`, but not `lib/`. A change
to `lib/build_common.sh` or `lib/patches.sh` therefore does not move the
`devel` image tag. The patches themselves are under `pkgs/` and do move it.

