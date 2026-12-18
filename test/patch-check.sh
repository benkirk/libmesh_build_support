#!/usr/bin/env bash
# test/patch-check.sh -- the source-patch step, exercised without building.
#
# Drives the real lib/build_common.sh + lib/patches.sh against a synthetic
# package and source tree, the way consumer-check.sh drives the real wrapper:
# every promise apply_patches makes is checked here, in seconds, with nothing
# but git.  Then lints every real pkgs/*/patches/*.patch.
#
# The whole scratch tree is placed INSIDE a git repository on purpose.  That is
# the trap _git_apply's ceiling exists for -- git apply run from a subdirectory
# of an unrelated repository silently skips the paths -- and the default
# BUILD_ROOT under this checkout is exactly that shape.  Every case below would
# "pass" with nothing applied if the ceiling were missing, so each one also
# asserts on the file contents.
set -euo pipefail

TOP="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
T="$(mktemp -d "${TMPDIR:-/tmp}/patch-check.XXXXXX")"
trap 'rm -rf "${T}"' EXIT
fail () { echo "FAIL: $*" >&2; exit 1; }
pass () { echo "ok    $*"; }

g () { git -c user.name=patch-check -c user.email=patch-check@example.invalid \
           -c init.defaultBranch=main "$@"; }

g init -q "${T}"                       # the enclosing, unrelated repository
PKG="${T}/pkgs/demo"
mkdir -p "${PKG}/patches"

#------------------------------------------------------------------------------
# An "upstream": two commits, exported the way a real patch is made.
UP="${T}/upstream"
g init -q "${UP}"
printf 'int one (void) { return 1; }\nint two (void) { return 2; }\n' > "${UP}/demo.c"
printf 'bin_PROGRAMS = demo\n' > "${UP}/Makefile.am"
g -C "${UP}" add -A && g -C "${UP}" commit -q -m base
g -C "${UP}" tag base

sed -i.bak 's/return 2;/return 22;/' "${UP}/demo.c" && rm -f "${UP}/demo.c.bak"
g -C "${UP}" commit -q -am "Fix two()"
sha1="$(g -C "${UP}" rev-parse HEAD)"
printf 'bin_PROGRAMS = demo\ndemo_SOURCES = demo.c\n' > "${UP}/Makefile.am"
g -C "${UP}" commit -q -am "List sources"
sha2="$(g -C "${UP}" rev-parse HEAD)"

header () {  # header SHA APPLIES-TO
  printf 'Description: test patch\n Indented continuation.\n'
  printf 'Origin: upstream, https://example.invalid/demo/commit/%s\n' "$1"
  printf 'Applied-Upstream: main\nApplies-To: %s\nAdapted: no\n' "$2"
}
{ header "${sha1}" "1.0 2.0"; g -C "${UP}" format-patch -1 --stdout "${sha1}"; } \
  > "${PKG}/patches/0001-fix-two.patch"
{ header "${sha2}" "1.0";     g -C "${UP}" format-patch -1 --stdout "${sha2}"; } \
  > "${PKG}/patches/0002-list-sources.patch"

# fresh_src [git] -- the upstream's 'base', as a tarball tree or a checkout.
fresh_src () {
  rm -rf "${T}/src"
  if [ "${1:-}" = git ]; then
    g clone -q "${UP}" "${T}/src" && g -C "${T}/src" checkout -q --detach base
  else
    mkdir -p "${T}/src" && g -C "${UP}" archive base | tar -x -C "${T}/src"
  fi
}

# run VERSION [VAR=VAL...] -- apply_patches in a subshell, as a recipe would.
# Prints the log; returns its status.  PATCHED_BUILD_INPUTS is echoed last.
run () {
  local v="$1"; shift
  rm -rf "${T}/stack" "${T}/work"
  ( cd "${T}" && env STACK="${T}/stack" WORK="${T}/work" TOPDIR="${TOP}" \
      PKG_NAME=demo PKG_VERSION="${v}" PKG_DIR=pkgs/demo/ "$@" \
      bash -c '. "${TOPDIR}/lib/build_common.sh"
               apply_patches "$1"
               echo "PATCHED_BUILD_INPUTS=${PATCHED_BUILD_INPUTS}"' _ "${T}/src" ) 2>&1
}
two_is () { grep -q "return $1;" "${T}/src/demo.c"; }

#------------------------------------------------------------------------------
fresh_src
out="$(run 1.0)" || { echo "${out}"; fail "1.0: apply failed"; }
two_is 22 || fail "1.0: 0001 reported applied, demo.c unchanged (the ceiling trap?)"
grep -q demo_SOURCES "${T}/src/Makefile.am" || fail "1.0: 0002 not applied"
grep -q 'PATCHED_BUILD_INPUTS=yes' <<<"${out}" || fail "1.0: a Makefile.am hunk did not set PATCHED_BUILD_INPUTS"
[ "$(ls "${T}/stack/etc/patches/demo" | wc -l)" -eq 2 ] || fail "1.0: etc/patches/demo/ does not hold both patches"
pass "applies in order, inside an unrelated repository; build inputs flagged; recorded in etc/patches/"

fresh_src
out="$(run 2.0)" || { echo "${out}"; fail "2.0: apply failed"; }
two_is 22 || fail "2.0: 0001 not applied"
grep -q demo_SOURCES "${T}/src/Makefile.am" && fail "2.0: 0002 applied to a version it does not list"
grep -q '0002-list-sources.patch: not for 2.0' <<<"${out}" || fail "2.0: skip not logged"
grep -q 'PATCHED_BUILD_INPUTS=no' <<<"${out}" || fail "2.0: PATCHED_BUILD_INPUTS set by a skipped patch"
pass "a version missing from Applies-To is skipped, and says so"

fresh_src
out="$(run 3.0)" || { echo "${out}"; fail "3.0: failed"; }
two_is 2 && [ ! -e "${T}/stack/etc/patches" ] || fail "3.0: something applied or recorded"
pass "no listed version: nothing applied, nothing recorded"

fresh_src git
out="$(run 1.0)" || { echo "${out}"; fail "git checkout: apply failed"; }
two_is 22 || fail "git checkout: 0001 not applied"
pass "applies to a git checkout as well as a tarball tree"

# Retirement: the source already has the change.
fresh_src; run 2.0 >/dev/null
if out="$(run 2.0)"; then fail "a patch already in the source was accepted"; fi
grep -q 'already contains 0001-fix-two.patch' <<<"${out}" || { echo "${out}"; fail "retirement message missing"; }
pass "a patch the source already contains is refused, naming the patch"

# No fuzz, and atomic: a tree whose context differs is left untouched.
fresh_src
sed -i.bak 's/int two/long two/' "${T}/src/demo.c" && rm -f "${T}/src/demo.c.bak"
if out="$(run 1.0)"; then fail "a patch with mismatched context was accepted"; fi
grep -q 'does not apply' <<<"${out}" || { echo "${out}"; fail "no 'does not apply' message"; }
grep -q 'long two (void) { return 2; }' "${T}/src/demo.c" || fail "a failed patch left a partial change"
pass "mismatched context is refused, and the tree is left as it was"

fresh_src
if out="$(run 1.0 PKG_PATCHES=no)"; then :; else echo "${out}"; fail "PKG_PATCHES=no failed"; fi
two_is 2 || fail "PKG_PATCHES=no still patched"
grep -q 'NOT applied (PKG_PATCHES=no)' <<<"${out}" || fail "PKG_PATCHES=no not logged"
pass "PKG_PATCHES=no builds the source as shipped, and says so"

# Provenance: a missing field, and a header on the wrong commit.
cp "${PKG}/patches/0001-fix-two.patch" "${T}/good.patch"
grep -v '^Adapted:' "${T}/good.patch" > "${PKG}/patches/0001-fix-two.patch"
fresh_src
if out="$(run 1.0)"; then fail "a patch without Adapted: was accepted"; fi
grep -q "no 'Adapted:' header field" <<<"${out}" || { echo "${out}"; fail "missing-field message"; }
sed "s|/commit/${sha1}|/commit/${sha2}|" "${T}/good.patch" > "${PKG}/patches/0001-fix-two.patch"
if out="$(run 1.0)"; then fail "an Origin naming another commit was accepted"; fi
grep -q 'the format-patch block is not that commit' <<<"${out}" || { echo "${out}"; fail "Origin mismatch message"; }
two_is 2 || fail "a refused header still patched the tree"
cp "${T}/good.patch" "${PKG}/patches/0001-fix-two.patch"
pass "a missing provenance field, or an Origin on the wrong commit, is refused before anything applies"

#------------------------------------------------------------------------------
echo "--- lint: the real patches"
( cd "${TOP}" && bash lib/patches.sh lint pkgs/*/patches/*.patch site/*/patches/*.patch )
echo "=== patch-check OK"
