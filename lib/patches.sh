#!/usr/bin/env bash
# lib/patches.sh -- the source-patch step.  docs/plans/SOURCE-PATCHES.md has
# the design; docs/EXTENDING.md the contract.
#
# Sourced by lib/build_common.sh, which gives every recipe apply_patches.  Also
# run directly as the linter the fast gate uses:
#
#     bash lib/patches.sh lint pkgs/*/patches/*.patch
#
# A patch is pkgs/<pkg>/patches/NNNN-<slug>.patch: a provenance header, then
# the verbatim 'git format-patch -1 <sha>' output.  git apply ignores everything
# before the first 'diff --git', so the header costs nothing to carry.
#
#   Description: one line, then indented continuation lines with the reason
#   Origin: upstream, https://github.com/<org>/<repo>/commit/<full sha>   | local
#   Applied-Upstream: where it landed, and which releases lack it
#   Applies-To: 1.7.9 1.8.4
#   Adapted: no | what had to change for it to apply, and why
#
# Applies-To is a list of versions, not a range: a range claims versions nobody
# built.  Retiring a patch from a version is deleting one word.

PATCH_REQUIRED_FIELDS="Description Origin Applies-To Adapted"

# The recipe's own patches/ directory, resolved NOW: build_common.sh is sourced
# at the top of build.sh, from make's working directory, which is what a
# relative PKG_DIR (pkgs/libmesh/) is relative to.  A recipe may cd before it
# calls apply_patches.
if [ -n "${PKG_DIR:-}" ]; then
  _PATCH_DIR="$(cd "${PKG_DIR}" 2>/dev/null && pwd)/patches"
fi

# patch_field FILE NAME -- a header field's first line.  Only the header is
# searched: the format-patch block below it is an email, and its own 'From:' or
# a commit message line must never be read as one of ours.  [0-9a-f]+ rather
# than {40}: mawk, Debian's awk, has no interval expressions.
patch_field () {
  awk -v k="$2" '
    /^From [0-9a-f]+ / || /^diff --git / { exit }
    index($0, k ": ") == 1 { print substr($0, length(k) + 3); exit }' "$1"
}

# patch_header_check FILE -- refuse a patch that cannot say where it came from.
# Run at build time on every patch in the directory, applicable or not, so a
# malformed one fails the build that carries it rather than the one that first
# needs it.
patch_header_check () {
  local f="$1" k v bad=0 sha
  for k in ${PATCH_REQUIRED_FIELDS}; do
    v="$(patch_field "${f}" "${k}")"
    [ -n "${v}" ] || { echo "${f##*/}: no '${k}:' header field" >&2; bad=1; }
  done
  grep -q '^diff --git ' "${f}" \
    || { echo "${f##*/}: contains no 'diff --git' -- not a patch git apply can read" >&2; bad=1; }
  # An upstream patch should be the commit it says it is.  format-patch writes
  # 'From <sha> Mon Sep 17 00:00:00 2001' first; that sha and the one in Origin
  # must agree, which catches a header pasted onto the wrong patch.
  v="$(patch_field "${f}" Origin)"
  case "${v}" in
    upstream,*/commit/*)
      sha="${v##*/commit/}"; sha="${sha%%[!0-9a-f]*}"
      grep -q "^From ${sha}" "${f}" \
        || { echo "${f##*/}: Origin names commit ${sha:-?}, but the format-patch block is not that commit" >&2; bad=1; } ;;
    upstream,*|local*) ;;
    *) [ -z "${v}" ] || { echo "${f##*/}: Origin must start 'upstream,' or 'local', not '${v}'" >&2; bad=1; } ;;
  esac
  return "${bad}"
}

# _git_apply SRC ARGS... -- git apply, run inside SRC and unable to see any
# repository ABOVE it.
#
# The ceiling is not decoration.  Run from a subdirectory of an unrelated
# repository, git apply treats the patch as relative to THAT repository's top
# and silently skips every path outside the current directory -- "applied", and
# nothing changed.  The default BUILD_ROOT, $(CURDIR)/_root, sits inside this
# very checkout, so a tarball tree would hit exactly that.  With the ceiling at
# the tree's parent, a tarball tree is "not a repository" and git apply behaves
# like patch(1); a git checkout still finds its own .git, which is inside it.
_git_apply () {
  local src="$1"; shift
  ( cd "${src}" && GIT_CEILING_DIRECTORIES="$(dirname "$(pwd)")" git apply "$@" )
}

# apply_patches SRC -- apply this package's patches for PKG_VERSION to the
# source tree SRC.  Call it right after fetch_src, before any bootstrap.
#
# Sets PATCHED_BUILD_INPUTS=yes when a patch touched the build system
# (configure.ac, Makefile.am, m4), which a tarball build must then regenerate:
# the release archive's configure was generated from the unpatched inputs.
#
# Fails the build, loudly, when a patch:
#   - lacks a provenance field;
#   - does not apply exactly (git apply: line offsets yes, fuzz never);
#   - is already in the source.  That is the retirement check: a pin bump onto
#     a release that carries the fix stops here, telling you to drop the version
#     from Applies-To, instead of passing silently.
#
# PKG_PATCHES=no (<PKG>_PATCHES=no on the make line) builds the source as
# upstream shipped it -- for a git ref that already has the fixes, where
# PKG_VERSION still names the pinned release.
apply_patches () {
  local src="$1" p name vers err applied=()
  PATCHED_BUILD_INPUTS=no
  export PATCHED_BUILD_INPUTS
  [ -d "${_PATCH_DIR:-}" ] || return 0
  set -- "${_PATCH_DIR}"/*.patch
  [ -e "$1" ] || return 0
  if [ "${PKG_PATCHES:-yes}" = no ]; then
    log "patches: NOT applied (PKG_PATCHES=no) -- building ${PKG_NAME} ${PKG_VERSION} as upstream shipped it"
    return 0
  fi
  require git
  for p in "$@"; do patch_header_check "${p}" || exit 1; done

  err="${BUILD_TMP}/patch.err"
  for p in "$@"; do
    name="${p##*/}"
    vers=" $(patch_field "${p}" Applies-To) "
    case "${vers}" in
      *" ${PKG_VERSION} "*) ;;
      *) log "patch ${name}: not for ${PKG_VERSION} (Applies-To:${vers% }); skipped"; continue ;;
    esac
    if _git_apply "${src}" --check "${p}" 2>"${err}"; then
      _git_apply "${src}" --whitespace=nowarn "${p}"
      applied+=("${p}")
      log "patch ${name}: applied ($(patch_field "${p}" Origin))"
      # --numstat reads the patch, touches nothing: added, deleted, path.
      if _git_apply "${src}" --numstat "${p}" | awk '{ print $3 }' \
           | grep -q -E '(^|/)(configure\.(ac|in)|Makefile\.am|aclocal\.m4|bootstrap|[^/]*\.m4)$'; then
        PATCHED_BUILD_INPUTS=yes
        log "patch ${name}: touches build-system inputs; configure must be regenerated"
      fi
    elif _git_apply "${src}" --reverse --check "${p}" 2>/dev/null; then
      echo "${PKG_NAME} ${PKG_VERSION} already contains ${name}." >&2
      echo "  Drop ${PKG_VERSION} from its Applies-To (delete the patch if no version is" >&2
      echo "  left), or build this source as-is with $(printf '%s' "${PKG_NAME}" | tr '[:lower:]' '[:upper:]')_PATCHES=no." >&2
      exit 1
    else
      echo "${name} does not apply to ${PKG_NAME} ${PKG_VERSION}, and no fuzz is allowed:" >&2
      sed 's/^/    /' "${err}" >&2
      exit 1
    fi
  done

  # The receipt: what was applied travels inside the artifact.  New files under
  # $STACK, so the source-install manifest records them and prune leaves them
  # alone; relocate/validate.sh lists them in etc/stack-manifest.json.
  if [ "${#applied[@]}" -gt 0 ]; then
    rm -rf "${STACK}/etc/patches/${PKG_NAME}"
    mkdir -p "${STACK}/etc/patches/${PKG_NAME}"
    cp "${applied[@]}" "${STACK}/etc/patches/${PKG_NAME}/"
    log "patches: ${#applied[@]} applied, recorded in etc/patches/${PKG_NAME}/"
  fi
}

# Standalone: the linter.
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  set -euo pipefail
  [ "${1:-}" = lint ] || { echo "usage: $0 lint FILE.patch..." >&2; exit 2; }
  shift
  bad=0 n=0
  for f in "$@"; do
    [ -e "${f}" ] || continue          # an unmatched glob: nothing to lint
    n=$((n + 1))
    if patch_header_check "${f}"; then
      echo "ok    ${f}  (Applies-To: $(patch_field "${f}" Applies-To))"
    else
      bad=1
    fi
  done
  echo "linted ${n} patch(es)"
  exit "${bad}"
fi
