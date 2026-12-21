#!/usr/bin/env bash
# One phase of the libMesh gate, in the devel image.  Called by
# .github/workflows/libmesh-gate.yml with IMAGE, CONFIG and METHOD set.
#
#   libmesh-gate-run.sh tools|configure|build|check|results|log
#
# The image's /src is the tracked tree of the commit it was built from, which
# is this commit -- its tag is the content hash that says so.  Only dev/ is
# mounted over it, because dev/ is not part of that hash.  The build tree is a
# named volume, so the phases share it and the job's later steps can read it.
set -euo pipefail
: "${IMAGE:?}" "${CONFIG:?}" "${METHOD:?}"
verb="${1:?usage: libmesh-gate-run.sh VERB}"

run () {
  docker run --rm \
    -v "${PWD}/dev:/src/dev:ro" \
    -v "${PWD}/libmesh-src:/libmesh" \
    -v libmesh-gate-dev:/opt/libmesh-dev-volume \
    -e LIBMESH_DEV_NAME=gate -e LIBMESH_DEV_CONFIG="${CONFIG}" \
    -e LIBMESH_DEV_METHODS="${METHOD}" -e LIBMESH_DEV_NP="${NP:-1}" \
    -e LIBMESH_DEV_TAIL=60 -e PROFILE=master -e TARGET_PLATFORM \
    "${IMAGE}" bash -c '
      set -e
      # Keep the build tree in the volume, at the path in-container.sh uses.
      mkdir -p /opt/libmesh-dev-volume
      [ -e "${BUILD_ROOT}/libmesh-dev" ] || ln -s /opt/libmesh-dev-volume "${BUILD_ROOT}/libmesh-dev"
      # The image holds an installed libMesh, opt only, beside PETSc.  A test
      # program finds PETSc by run path, so it would load that libmesh_opt
      # and not the one under test.  Take it out of this container.
      s="${BUILD_ROOT}/stack"
      rm -rf "$s"/lib/libmesh_* "$s"/lib/libtimpi_* "$s"/lib/libmetaphysicl* \
             "$s"/lib/pkgconfig/libmesh* "$s"/lib/pkgconfig/timpi* "$s"/lib/pkgconfig/metaphysicl* \
             "$s"/include/libmesh "$s"/include/timpi "$s"/include/metaphysicl "$s"/bin/libmesh-config
      cd /src && "$@"' _ "$@"
}

case "${verb}" in
  # The whole log, compressed: a failing test's output is rarely at the end.
  log) run bash -c 'gzip -c "${BUILD_ROOT}/libmesh-dev/build/gate/${LIBMESH_DEV_CONFIG}/check.out"' ;;
  *)   run make libmesh-dev DEV_ARGS="${verb}" ;;
esac
