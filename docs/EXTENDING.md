# Adding your own packages

Anything in `site/*/` is discovered automatically and joins the build graph.
`site/` is gitignored, so you can layer proprietary recipes on top of this repo
without forking it or carrying a patch. How the pipeline treats what you install
is in [`DESIGN.md`](DESIGN.md), which also explains the `A<n>` citations.

```sh
cp -r pkgs/_template site/mysolver
$EDITOR site/mysolver/pkg.mk site/mysolver/build.sh
make build
```

## Worked example

`examples/site-package/` is a complete, working package — copy it and edit:

```sh
cp -r examples/site-package site/my-solver
make build
```

It lives under `examples/` rather than `site/` so it can be tracked; it was
proven end to end by a clean `make all` with it copied into `site/` (A33), and
nothing runs it automatically today. It shows two things the template does not:
a package with **no `PKG_URL`** (it generates its own sources), and one that
declares `PKG_DEPS`.

## Consuming this repo as a submodule

`site/` layers your packages *inside* a checkout of this repo. The **submodule
consumer** path is the mirror image: **your** repository is the top level, this
repo is vendored as a git submodule, and you maintain nothing of ours — just
your own `packages/<name>/{pkg.mk,build.sh}` and a one-screen wrapper `Makefile`.

It is the *same* mechanism, inverted. There is no consumer-specific dialect: the
`pkg.mk` and `build.sh` contracts below are unchanged, discovery is still
`SITE_DIRS`, and your packages get the identical build → relocate → validate →
pack treatment. The wrapper just points `SITE_DIRS` back at your `packages/` and
redirects `BUILD_ROOT`/`DIST_DIR` out of the submodule checkout, then forwards
every goal to a single sub-make:

```sh
git submodule add https://github.com/benkirk/libmesh_build_support build_support
cp build_support/examples/consumer/Makefile .
cp -r build_support/examples/consumer/packages .   # or write your own
make PROFILE=stable all
```

`examples/consumer/` is the complete, tracked, copy-me template — a wrapper
`Makefile`, plus `hello` (a shared library on libMesh) and `goodbye` (an app on
your **own** `hello`), so it exercises a two-deep customer chain
(`goodbye → hello → libmesh`). See its `README.md`. `build.sh` scripts there
source `"${TOPDIR}/lib/build_common.sh"` exactly as any recipe does — `TOPDIR`
is the submodule root, supplied by the framework, so it resolves even though
your recipe lives outside the submodule.

Two gates keep this path working: `checks.yml` runs `test/consumer-check.sh
discovery` on every push (the wrapper forwards, packages are discovered, graph
orders `libmesh → hello → goodbye`), and the weekly `consumer-stack` job in
`extended.yml` builds those packages for real.

## Iterating on a recipe

```sh
cd docker && docker compose run --rm shell   # then, inside:
make shell                                   # the build environment, interactively
make my-solver                               # just yours; deps come from stamps
rm "$WORK"/stamps/my-solver.stamp            # what make looks at -- delete to rebuild
```

`make shell` runs the same `activate_toolchain` your `build.sh` runs, so `CC`,
`CXX`, `FC`, `CPPFLAGS`, `LDFLAGS`, `PKG_CONFIG_PATH` and the ISA wrappers are
exactly what the recipe will see. **Do not export `CPPFLAGS`/`LDFLAGS` by hand
to compensate** — `activate_toolchain` scrubs those on entry, deliberately, so
anything you set in your shell is gone by the time your recipe compiles.
`make shell-check` is the gate on all of this: it builds a libMesh example
through that shell with no hand-written flags at all.

Every package writes its full log to `$WORK/logs/<name>.log`; on failure only
the last 40 lines are echoed, so read the file for anything else.

## Getting your package tested

Install an executable into **`$STACK/libexec/stack-tests/`** and `test/run.sh`
will run it — serially and under `mpiexec`, in place and again from the
relocated tree inside `distcheck`. No edit to the harness is needed.

The assertion is deliberately weak — exit 0, and some output — because the
harness cannot know what your program prints. What it does check is the part
that matters: the binary *loads*, every library resolved, from wherever the tree
now lives. The directory is its own namespace because `libexec/` is shared with
conda packages.

## `pkg.mk` contract

```make
PKG_NAME    := mysolver
PKG_VERSION := 2.1.0
PKG_URL     := https://example.com/mysolver-2.1.0.tar.gz
PKG_DEPS    := libmesh trilinos # other package names, space-separated; conda env is implicit
PKG_STAGE   := build            # build (default) | optional
PKG_SOURCE  := tarball          # tarball (default) | git
PKG_PATCHES := yes              # yes (default) | no: skip patches/

$(eval $(call declare_pkg))
```

`declare_pkg` snapshots these into namespaced variables, so every recipe can use
the same plain `PKG_*` names without clobbering its neighbors. Assign with
`:=`, never `?=` — the snapshot clears each name afterward, leaving it
*defined-but-empty*, so a `?=` in any package included after the first silently
does nothing.

`PKG_DEPS` is a space-separated make list of package directory names — a comma
would be read as part of the name. Each becomes a stamp prerequisite, so
independent packages build concurrently under `make -jN`. `PKG_STAGE := optional` still gives the package
its own target (`make mysolver`) and it is still relocated, validated and packed
if built — it just isn't built by `make build`. `make print-config` lists both
sets.

`PKG_SOURCE := git` builds from a repository instead of a release archive and
then needs `PKG_GIT_URL` and `PKG_GIT_REF` (any tag, branch or SHA).
`pkgs/libmesh/` is the worked example — it exposes the choice as
`LIBMESH_SOURCE`, so `make LIBMESH_SOURCE=git build` switches it without editing
a tracked file. **The stamp ignores version, URL and source mode** — delete it,
or `make clean`, when changing *what* is built (`DESIGN.md`, constraints). It
does track `build.sh` and `patches/*.patch`.

## `build.sh` contract

Receives `STACK`, `WORK`, `SRC_CACHE`, `CONDA_HOME`, `NPROC`, `MAKE_J_L`,
`TARGET_PLATFORM`, `BLAS_PROVIDER`, `MPI_FAMILY`, `RPATH_MODE`, `ISA_BASELINE`,
`USE_WRAPPERS`, `PROFILE`, the version pins, `TRILINOS_KOKKOS`,
`TRILINOS_OPENMP`, `TOPDIR`, and its own `PKG_NAME` / `PKG_VERSION` / `PKG_URL` /
`PKG_DIR` / `PKG_SOURCE` / `PKG_GIT_URL` / `PKG_GIT_REF` / `PKG_PATCHES`.

Prefer `make $MAKE_J_L` over a bare `make -j$NPROC`: it carries a `-l` load cap,
which is what keeps a shared build host usable.

`activate_toolchain` exports `LDFLAGS="-L$STACK/lib -Wl,-rpath,$STACK/lib"` and
`CPPFLAGS="-I$STACK/include"`, on top of whatever conda's `activate.d` scripts
set — which is where `-Wl,-rpath-link` comes from. Append to those rather than
replacing them.

Sourcing `lib/build_common.sh` gives you `activate_toolchain`, `list_build_env`,
`download_src`, `fetch_git`, `fetch_src`, `apply_patches`, `log`, `require`, `clean_build_tmp`,
and a `BUILD_TMP` scratch directory. Call `list_build_env` right after
`activate_toolchain` — when a build fails three hours in, the log is all you
have. `fetch_src` dispatches on `PKG_SOURCE` and leaves the sources at the same
path either way; `fetch_git` keeps a bare mirror in `SRC_CACHE`.

Where the tools come from decides what your recipe must `require`: git is in the
builder image with `curl` and `tar`; autoconf, automake and libtool are in the
conda env, pruned from the artifact (why: `DESIGN.md`). A git-mode recipe runs
its own bootstrap; the framework fetches, it does not autoreconf for you:

```sh
case "${PKG_SOURCE}" in
  tarball) require curl tar ;;
  git)     require git autoconf automake libtool ;;
esac
fetch_src
apply_patches "${src}"
[ "${PKG_SOURCE}" = git ] && ( cd "${src}" && ./bootstrap )
```

**Patching upstream source.** `apply_patches` applies
`<pkg>/patches/NNNN-<slug>.patch` in name order: `git format-patch -1 <sha>`
output under a header saying where it came from.

```
Description: one line; indented lines below it with the reason
Origin: upstream, <commit URL>          (or: local)
Applied-Upstream: where it landed; which releases lack it
Applies-To: 1.7.9 1.8.4                 (versions, never a range)
Adapted: no | what changed to make it apply, and why
```

`git apply` takes it whole or not at all, with no fuzz. The build stops on a
patch that does not apply, on a missing field, and on one the source already
contains: drop that version from `Applies-To`, which is how a patch retires.
`<PKG>_PATCHES=no` builds the source as shipped. A patch to `configure.ac`,
`Makefile.am` or m4 sets `PATCHED_BUILD_INPUTS=yes`: regenerate configure then,
even from a tarball. What was applied ships in `etc/patches/<pkg>/` and as
`source_patches` in `etc/stack-manifest.json`. `pkgs/libmesh/patches/` is the
worked example and `test/patch-check.sh` the contract.

Three rules that matter:

1. **Install into `$STACK`.** One merged prefix is what makes every RPATH a
   simple `$ORIGIN/../lib`. Do not invent a sub-prefix.
2. **Build shared.** `--enable-shared --disable-static`, or the CMake
   equivalent. Link with an *absolute* rpath into `$STACK/lib`
   (`activate_toolchain` sets this); `relocate/patchelf.sh` converts it to
   `$ORIGIN` later. Do not inject `$ORIGIN` at configure time — libtool mangles
   it, and the normalization pass exists so you don't have to fight that.
3. **Do not set `-march` yourself.** `activate_toolchain` puts the ISA wrappers
   ahead of everything on `PATH`, and they append `-march=$ISA_BASELINE` after
   whatever your build system passes; `-march=native` is refused. Anything you
   set will simply lose; if your package needs a *higher* baseline, raise
   `ISA_BASELINE_*` — a decision about the whole artifact, not one package.
   `relocate/isa-scan.py` then disassembles every shipped object and the final
   validate fails on anything above the baseline. On x86 an object containing
   `CPUID` is bucketed as runtime dispatch automatically; anything else that
   legitimately exceeds the baseline must be added to the `DISPATCH` tuple in
   `relocate/validate.sh`. Mechanism: `wrappers/README.md`; why: `DESIGN.md`.

Logs land in `$WORK/logs/<name>.log`; on failure the tail is printed.

## Hooks

`hooks/<stage>/*.sh` run in sorted order with the same environment. Stages:
`pre-conda`, `post-conda`, `pre-build`, `post-build`, `pre-test`, `post-test`,
`pre-relocate`, `post-relocate`, `pre-slim`, `post-slim`, `pre-dist`,
`post-dist`. `pre-build` runs once, before the first package, not once per
package. Use these for site policy — extra validation, signing, publishing —
rather than editing tracked files.

## The shipped artifact has no compiler

`conda/prune.list` drops `gcc_impl` and the sysroot — about 530 MB — so the
tarball ships `mpicc` and nothing behind it. That is deliberate: the supported
way to build against this stack is **inside the template, before the prune**,
which is what `site/` is for. A customer compiling against the shipped tarball
uses their own compiler; `mpicc -show` and `MPICH_CC` still serve them.

## Things that will bite you

- **`-rpath-link` is inherited, not granted — and it does not travel.** Inside
  the template it arrives from conda's `activate-gcc_<platform>.sh`, which
  `activate_toolchain` sources, so a recipe links `-lpetsc` and never notices.
  A consumer of the *shipped tree* has no `activate.d` to source, and neither
  `libmesh-config` nor the `.pc` files emit it — so the same link fails on
  `undefined reference` to symbols `ldd` reports as fully resolved, because
  `ld` uses neither `-L` nor `-rpath` to resolve a linked library's own
  `DT_NEEDED` entries. Pass `-Wl,-rpath-link,$STACK/lib` explicitly in anything
  a customer runs. Same shape: a consumer of a Kokkos built with the OpenMP
  backend must pass **`-fopenmp`** or the headers `#error` outright, and
  whether that backend is on is per-profile — ask the artifact, as
  `test/smoke/Makefile` does.
- **`dlopen`ed plugins are invisible to `ldd`**, which is why `prune.sh` works
  by whole conda package and never touches files a source build installed, and
  `slim.sh` removes only named directories and file patterns (`.la`, `.a`, docs;
  under `SLIM_PROFILE=runtime` also `include/`, pkgconfig, cmake, `*-config`
  and the UCX GPU plugins) — never by closure. Keep runtime-loaded modules under
  the tree and out of those paths.
- **Absolute paths in generated text files** (`.pc`, `*Config.cmake`,
  `*-config` scripts) must be rewritten. `relocate/fixup-text.sh` handles the
  common cases; check yours with `grep -r "$BUILD_ROOT" "$STACK"`.
- **Libtool `.la` files** are removed wholesale — they are a relocation
  landmine. Don't depend on them.
- **Make fragments cannot survive a space in the install path** — GNU make's
  path functions are list functions. Binaries and `.pc` files are fine; make
  integration you install inherits the limitation (`DESIGN.md`, A32).
- **A source package cannot be rebuilt over its own previous install** — the
  headers it installed change what `configure` finds next time (A30). The build
  that counts starts from a clean `$STACK`.
- **`configure` scripts wander the host.** Autoconf macros of the
  `--with-foo=DIR` kind fall back to `/usr`, `/usr/local`, `/opt` and `$FOO_ROOT`
  when not told where to look, and a dev package on the build host then follows
  the artifact everywhere. Point them at `$STACK` explicitly (see the optional-
  package flags in `pkgs/libmesh/build.sh`), and pipe whatever your recipe
  installs as a compile-line contract (`foo-config`, `.pc`) through
  `assert_no_host_paths` from `lib/build_common.sh`.
- **Finding a header is not the same as recording where it is.** `activate_toolchain`
  puts `-I$STACK/include` on `CPPFLAGS`, so a probe can *succeed* against the
  stack while still writing its own default — `/usr/include` — into the flags it
  exports. libMesh's `nlopt.m4` does exactly that, and with neither flag nor
  `$NLOPT_DIR` set it exports the degenerate `-I` and `-L -lnlopt`. Pass the
  explicit `--with-foo-include` / `--with-foo-lib` even when the build already
  works without them.
- **A silently disabled feature is the default failure mode.** An optional
  package that cannot be found does not fail a build; it prints one line and
  turns itself off. `--enable-tecio` was in `pkgs/libmesh/build.sh` from v0 and
  `HAVE_TECPLOT_API` was never once defined in a shipped artifact. If your
  recipe asks for a feature, assert on the generated config header that it is
  there — a flag is a request, not a receipt.
