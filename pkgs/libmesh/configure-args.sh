# shellcheck shell=bash
# libmesh_configure SRC PREFIX METHODS [EXTRA CONFIGURE ARGS...]
#
# Runs libMesh's configure in the current directory, pointed into the stack.
# Sourced by pkgs/libmesh/build.sh, which installs the stack's libMesh, and by
# dev/in-container.sh, which builds a libMesh worktree for development.  One
# list, so that a development build probes exactly what the shipped one does.
#
# What a caller adds through EXTRA is what differs between the two:
#   the recipe   --disable-dependency-tracking (one build, never rebuilt) and
#                --enable-blocked-storage (what the stack ships)
#   development  neither: an edited header must rebuild its dependents, and
#                upstream's own tests run in upstream's default configuration
#
# Needs lib/build_common.sh sourced and activate_toolchain run: it uses
# ${STACK}, log, and the compiler wrappers on PATH.
libmesh_configure () {
  local src="$1" prefix="$2" methods="$3"
  shift 3

  # PETSc is installed with --prefix, so PETSC_ARCH is empty by construction.
  # Saying so explicitly stops libMesh's configure from picking up a stale value
  # and looking for lib/${PETSC_ARCH}/ that was never built.
  export PETSC_DIR="${STACK}"
  export PETSC_ARCH=""

  # --with-boost=$STACK and --with-vexcl=no: point libMesh's configure INTO the
  # stack instead of letting it wander the host.
  #
  # Without them, libMesh's m4/ax_boost_base.m4 walks $BOOST_ROOT /usr /usr/local
  # /opt /opt/local for a Boost, and contrib/metaphysicl's optional VexCL probe
  # (m4/common/vexcl.m4, via Sigoure boost.m4) walks /usr/include and friends
  # too.  The conda compiler never sees the host's /usr/include on its own -- its
  # default search path is the sysroot's -- so those explicit probes are the ONLY
  # way a host Boost gets in.  On a Rocky 8 host with boost-devel 1.66 it did:
  # metaphysicl found /usr/include, took -I/usr/include, could not compile
  # boost/system/error_code.hpp with it, and died -- fatal, inside an OPTIONAL
  # probe, because the 1.7 branch's metaphysicl predates the fix that made a
  # broken Boost non-fatal there.  Had it survived, libMesh proper would have
  # adopted the host Boost instead of its bundled subset: LIBMESH_HAVE_EXTERNAL_BOOST
  # and -I/usr/include/ baked into the installed libmesh-config and .pc files, a
  # host path in a stack whose premise is that the host does not matter.
  #
  # --with-boost=<dir> makes ax_boost_base look ONLY under <dir>/include and
  # forwards to metaphysicl (AX_SUBDIRS_CONFIGURE passes every top-level arg),
  # whose boost.m4 then looks only under <dir>/include and <dir> and ignores
  # BOOST_ROOT.  $STACK now holds conda's libboost-headers, so both find it there
  # as an in-stack EXTERNAL Boost -- which is the intended answer, and why the
  # assertion below asks WHERE the Boost is rather than whether there is one.
  # libMesh's bundled contrib/boost subset (present through 1.8.x, gone on devel)
  # is what a stack without one falls back to.  --with-vexcl=no skips metaphysicl's
  # whole VexCL block -- the Boost library chain that was fatal, and an OpenCL header
  # probe of /usr/include with it.  VexCL is a metaphysicl test dependency libMesh
  # never uses.
  #
  # Why not the obvious flags: --disable-boost on 1.7/1.8 disables the bundled
  # subset too ("without either external or built-in"), changing the artifact;
  # --with-boost=no is mishandled by libMesh's CONFIGURE_BOOST -- it skips the
  # whole AX_BOOST_BASE body, so external_boost_found stays yes and you get a
  # bogus HAVE_EXTERNAL_BOOST with no include path and no subset.  Both checked
  # against m4/boost.m4 and m4/ax_boost_base.m4 at v1.7.8, v1.8.0 and devel.
  #------------------------------------------------------------------------------
  # Fail here if the env does not hold what the flags below are about to point at.
  #
  # A stale conda/lock is exactly how that happens, and it happens SILENTLY: a
  # lock shadows the spec list in conda/bootstrap.sh, so adding a package there
  # without refreshing the lock leaves the package absent and every --with- flag
  # below pointing at nothing.  configure would then quietly fall back -- to the
  # bundled Eigen, to no XDR, to no Tecplot -- and the first evidence would be a
  # feature missing from an artifact nobody was looking at.  Two lines here beat
  # reading a 4000-line config.log later.
  for f in include/boost/version.hpp \
           include/eigen3/Eigen/Dense \
           include/tirpc/rpc/xdr.h \
           include/X11/Intrinsic.h \
           include/X11/X.h \
           include/glpk.h; do
    [ -e "${STACK}/${f}" ] || {
      echo "the env is missing ${f}, which this recipe configures against." >&2
      echo "  Refresh the lock: make conda IGNORE_LOCK=1 && make conda-lock" >&2
      exit 1; }
  done

  #------------------------------------------------------------------------------
  # XDR: the same destination by two different roads, because libMesh changed how
  # it asks.
  #
  # 1.8.x has --with-xdr-include / --with-xdr-libname.  Given them, configure tries
  # ONLY that path ("to avoid accidentally bringing in any unwanted system RPC
  # headers", says the m4) and records the result in libmesh_optional_INCLUDES and
  # _LIBS -- exported, relocatable, exactly what we want.
  #
  # 1.7.x has neither flag.  Its whole XDR probe is: link-test <rpc/xdr.h> with
  # the ambient CPPFLAGS and LIBS, and if that fails, retry with a HARD-CODED
  # -I/usr/include/tirpc -ltirpc -- which, on a host that has libtirpc-devel, it
  # then writes into libmesh_optional_INCLUDES.  A host path in the artifact.  So
  # the ambient flags are the only lever there, and winning that FIRST test is
  # what stops the /usr/include/tirpc fallback from ever running.
  #
  # They are a lever on this build only, though, NOT on what libMesh exports:
  # 'libmesh-config --cppflags' emits per-METHOD flags (-DNDEBUG), not configure's
  # CPPFLAGS, and 1.7.x records nothing about XDR in libmesh_optional_INCLUDES.
  # Consumers are served by the include/rpc symlink above instead -- measured, and
  # the reason it exists.
  #
  # Which road is taken is decided by asking the configure script what it accepts,
  # not by parsing PKG_VERSION: PKG_SOURCE=git can be any ref at all, and the flag
  # either exists in that source or it does not.
  #------------------------------------------------------------------------------
  # Put tirpc's headers where an -I${STACK}/include can see them.
  #
  # conda's libtirpc installs under include/tirpc/rpc/, mirroring the distro
  # layout that deliberately keeps those headers away from glibc's own sunrpc
  # ones.  Nothing in this stack has glibc sunrpc headers to collide with -- the
  # 2.28 sysroot does not ship them, which is exactly why XDR was off here until
  # now -- and libMesh's PUBLIC include/libmesh/xdr_cxx.h does
  #
  #     #include <rpc/rpc.h>
  #
  # under HAVE_XDR.  On 1.8.x the path reaches a consumer because
  # --with-xdr-include is recorded in libmesh_optional_INCLUDES.  On 1.7.x there
  # is no such flag and no way to add one: m4/libmesh_optional_packages.m4 sets
  # libmesh_optional_INCLUDES="" at the top of the macro, so even a command-line
  # assignment is wiped.  Measured on 1.7.9 without this link: a consumer
  # compiling '#include <libmesh/xdr_cxx.h>' with exactly the flags
  # 'libmesh-config --cppflags --cxxflags --include' emits dies on
  # "rpc/rpc.h: No such file or directory".  Turning XDR on would have taken a
  # header that compiles today and broken it.
  #
  # So the include path libMesh already exports is made sufficient.  Relative, so
  # it survives relocation; created before configure, so the probe below sees it;
  # and the manifest trap records it in etc/source-files.txt, which is what stops
  # prune.sh from treating it as a conda-owned path.  The receipt is the contract
  # compile after 'make install'.
  # All three top-level entries, not just rpc/: rpc/types.h includes <netconfig.h>,
  # which tirpc keeps beside rpc/ rather than inside it.  Linking only rpc/ got as
  # far as rpc/rpc.h and died on netconfig.h -- found by the contract compile
  # below, which is the whole reason it exists.  The result is the layout glibc's
  # own sunrpc had in /usr/include: rpc/, rpcsvc/, netconfig.h.
  for _e in rpc rpcsvc netconfig.h; do
    [ -e "${STACK}/include/${_e}" ] && continue
    [ -e "${STACK}/include/tirpc/${_e}" ] || continue
    ln -s "tirpc/${_e}" "${STACK}/include/${_e}"
    log "linked include/${_e} -> tirpc/${_e}"
  done

  xdr_inc="${STACK}/include/tirpc"
  xdr_flags=()
  xdr_libs=""
  if grep -q -- '--with-xdr-include' "${src}/configure"; then
    xdr_flags=( --with-xdr-include="${xdr_inc}" --with-xdr-libname=tirpc )
    log "XDR: --with-xdr-include=${xdr_inc} (this libMesh takes the flag)"
  else
    export CPPFLAGS="${CPPFLAGS} -I${xdr_inc}"
    xdr_libs=" -ltirpc"
    log "XDR: via CPPFLAGS and LIBS (this libMesh has no --with-xdr-include)"
  fi

  # libMesh 1.9 bundles qhull and installs it as two static archives, which
  # libmesh-config then names to every consumer.  relocate/slim.sh removes every
  # .a, so nothing would link.  Off, where the flag exists.
  local qhull_flags=()
  if grep -q -- '--disable-qhull' "${src}/configure"; then
    qhull_flags=( --disable-qhull )
  fi

  # ${arr[@]+"${arr[@]}"} rather than a bare "${arr[@]}": under 'set -u' an empty
  # array expansion is an unbound-variable error in bash before 4.4, and
  # almalinux:8 ships 4.4.19 -- close enough to the line to not stand on it.
  "${src}"/configure \
      --prefix="${prefix}" \
      --enable-shared --disable-static \
      --with-cxx="$(command -v mpicxx)" \
      --with-cc="$(command -v mpicc)" \
      --with-f77="$(command -v mpif77)" \
      --with-fc="$(command -v mpif90)" \
      --disable-strict-lgpl \
      --with-thread-model=pthread \
      --with-methods="${methods}" \
      --enable-unique-id \
      --enable-tecio --with-tecio-x11-include="${STACK}/include" \
      --enable-glpk \
        --with-glpk-include="${STACK}/include" \
        --with-glpk-lib="${STACK}/lib" \
      --disable-nlopt \
      --enable-hdf5 --with-hdf5="${STACK}" \
      --enable-petsc-required \
      --with-boost="${STACK}" \
      --with-vexcl=no \
      --with-eigen-include="${STACK}/include/eigen3" \
      ${xdr_flags[@]+"${xdr_flags[@]}"} \
      ${qhull_flags[@]+"${qhull_flags[@]}"} \
      PETSC_DIR="${STACK}" \
      LIBS="-lm -L${STACK}/lib -lz${xdr_libs}" \
      --disable-dap \
      "$@"
}
