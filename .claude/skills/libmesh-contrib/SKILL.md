---
name: libmesh-contrib
description: >-
  Reference for changing libMesh itself in a worktree built with dev/libmesh:
  how to add a source file, a unit test or an example so the build sees it,
  which tracked files are generated, the code conventions, and how to run one
  test. Load before writing or reviewing libMesh code for the structured-mesh
  stack.
---

# Changing libMesh

libMesh is an autotools project that keeps its generated build files in git.
Most surprises come from that. Paths are relative to a libMesh worktree
(`dev/stack path KEY`); `dev/` commands run from this repository.

## Read first

1. AGENTS.md at the top of the libMesh tree: upstream's own rules. It wins
   over this file for code, commits and whatever goes upstream. A draft on
   the fork, and a review, still say what was tested and what was not. How to
   build and run is answered by `docs/LIBMESH-DEV.md` and
   `$LIBMESH_RUNS/local.md`, so do not ask the user for it.
2. The issue for your stack key (`gh issue view N -R benkirk/libmesh`).
3. The design sections it links, in `doc/structured_mesh/` of the worktree.
4. `doc/structured_mesh/compatibility.md`: the gate, and your key's row.
5. `docs/LIBMESH-DEV.md` here, for the tools.

## Adding a header or a source file

1. Put the header under `include/<area>/` and the source under `src/<area>/`
   (`mesh`, `geom`, `partitioning`, `base`, ...). Headers are included as
   `"libmesh/name.h"`, whatever directory they are in.
2. Regenerate the lists, each from its own directory:
   - `cd include && ./rebuild_include_HEADERS.sh`
   - `cd include/libmesh && ./rebuild_makefile.sh`
   - `cd src && ./rebuild_libmesh_SOURCES.sh`
3. `dev/libmesh -k KEY bootstrap`, then `configure` and `build`.
4. `git status`: `include/include_HEADERS`, `include/libmesh/Makefile.am`,
   `src/libmesh_SOURCES`, and the `Makefile.in` files that include them. A
   diff that touches every `Makefile.in` means the wrong autotools ran;
   `dev/libmesh bootstrap` uses the versions that wrote the tracked files.

## Adding a unit test

- Tests are CppUnit, one class per file under `tests/<area>/`.
- Add the file to `unit_tests_sources` in `tests/Makefile.am`, in sorted
  position, as a new line. The gate lets a build list gain lines only, so do
  not append after the last entry (that edits its line).
- Then `bootstrap`, `configure`, `build`.
- Shape of a test:

      #include "test_comm.h"
      #include "libmesh_cppunit.h"
      class CartesianMeshTest : public CppUnit::TestCase {
      public:
        LIBMESH_CPPUNIT_TEST_SUITE( CartesianMeshTest );
        CPPUNIT_TEST( testNeighbors );
        CPPUNIT_TEST_SUITE_END();
        void testNeighbors() { Mesh mesh(*TestCommWorld); /* ... */ }
      };
      CPPUNIT_TEST_SUITE_REGISTRATION( CartesianMeshTest );

- Use `*TestCommWorld`, never `MPI_COMM_WORLD`. Guard by dimension
  (`#if LIBMESH_DIM > 2`) and by feature (`#ifdef LIBMESH_ENABLE_AMR`) as the
  neighboring tests do.
- Run it: `dev/libmesh -k KEY test CartesianMeshTest`, then with `-n 2`,
  `-n 4` and `-n 7`. The pattern is a regular expression on the suite and
  test names.

## Adding an example

- A directory `examples/<group>/<name>/` with `<name>.C`, `run.sh` and
  `Makefile.am`, copied from a neighbor.
- Register it in three places, as new lines: `SUBDIRS` in
  `examples/Makefile.am`, `AC_CONFIG_FILES` in `configure.ac`, and the
  example's own `Makefile.am`.
- `run.sh` is what `make check` runs. Keep it to seconds on one rank.

## Conventions

- Two-space indentation, braces on their own line, no tabs; the `clang-format`
  file at the top of the tree is the reference. Match the file you are in.
- Namespace `libMesh`. Types `dof_id_type`, `processor_id_type`,
  `boundary_id_type`, `subdomain_id_type`, `Real`, never bare `int` or
  `double` for those.
- Assertions: `libmesh_assert` family (compiled out in `opt`),
  `libmesh_error_msg` for a user-facing failure, `libmesh_not_implemented()`.
- `LOG_SCOPE("function()", "Class")` in anything worth timing.
- Parallel code goes through `Parallel::Communicator` (`this->comm()`), and
  must be correct on a `DistributedMesh`, where remote elements are absent.
- `closed()` and flags like it can differ between ranks. Reduce such a flag
  over the communicator before a collective call depends on it.
- A public method that is no longer useful is deprecated, not removed:
  `libmesh_deprecated()`, inside `#ifdef LIBMESH_ENABLE_DEPRECATED`.
- A fix and its unit test are separate commits.
- Doxygen comments on public declarations: what it does and what it assumes.
  A comment states what is true now; history belongs in the commit message.
- American spelling in comments and docs. Upstream's existing text is left
  as it is.

## Before asking for review

- For a stack key, `dev/gate -k KEY --policy-only` is clean.
- New tests pass in `devel` and `dbg`, on 1, 2, 4 and 7 ranks, in
  `replicated` and `parmesh`.
- For a stack key, `dev/gate -k KEY` passes, and a design change is in
  `doc/structured_mesh/` in the same branch.
- Before and after are worded "now takes 24 s vs 34 s previously", with the
  command and the machine's processor.
