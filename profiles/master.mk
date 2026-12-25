# profiles/master.mk -- libMesh's master branch, with the newest PETSc and the
# newest Trilinos that still has what this stack ships.
#
# libMesh master publishes no release tarball, so this is the one profile that
# builds libMesh from git by default: clone, submodules, ./bootstrap.
#
# PINNED to a commit, not to the branch.  Two builds of one commit of this repo
# must be the same libMesh, and a red PR must mean this repo changed.  The live
# branch is extended.yml's weekly libmesh-master-tip job.  To bump: take a
# commit that job built green, put its full SHA below, and check that AC_INIT in
# its configure.ac still says LIBMESH_VERSION.  To try one without editing:
#
#     make PROFILE=master LIBMESH_GIT_REF=<sha, tag or branch> all
#
# a2ca2c5558 is devel as of 2026-12-23, 34 commits past master's 786737b63d: it has
# the blocked-storage fix (libMesh PR 4699), which master does not.
LIBMESH_VERSION  ?= 1.9.0-pre
LIBMESH_SOURCE   ?= git
LIBMESH_GIT_REF  ?= a2ca2c555845246f41c1504854b9e49499793e54

# The PETSc release MOOSE pins beside its own libMesh master commit.
PETSC_VERSION    ?= 3.26.2

# NOT 17.x: Trilinos 17 removed Epetra and Pliris.  Pliris is one of the two
# packages this stack has enabled since v0, and Epetra is what
# test/smoke/trilinos_smoke.C runs.
TRILINOS_VERSION ?= 16-2-2

# As in bleeding.mk, for the reasons given there.
TRILINOS_KOKKOS  ?= auto
TRILINOS_OPENMP  ?= on
