# shellcheck shell=bash
# Shared by the dev/ tools: where things are, the local configuration, and the
# laptop slot.  Sourced, never run.
#
# Machine-local facts live OUTSIDE this repository, in the exchange directory:
#   ${LIBMESH_RUNS}/local.conf    shell assignments, read below if present
# Nothing private belongs in a tracked file here.

DEV_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC2034  # used by the tools that source this
REPO_ROOT="$(dirname "${DEV_DIR}")"
: "${LIBMESH_RUNS:=${HOME}/codes/libmesh.runs/structured-mesh}"
# shellcheck disable=SC1091
[ -r "${LIBMESH_RUNS}/local.conf" ] && . "${LIBMESH_RUNS}/local.conf"

: "${LIBMESH_CHECKOUT:=${HOME}/codes/libmesh}"            # the main checkout
: "${LIBMESH_WORKTREES:=${HOME}/codes/libmesh.worktrees}" # one directory per branch
: "${LIBMESH_REMOTE:=benkirk}"                            # the fork's remote name
: "${LIBMESH_REPO:=benkirk/libmesh}"                      # the fork, for gh
: "${LIBMESH_INTEGRATION:=structured-mesh}"               # the integration branch
: "${LIBMESH_DEV_PROJECT:=lmdev}"                         # compose project of the dev build root

die () { echo "$(basename "$0"): $*" >&2; exit 1; }

# The stack: "key issue branch base" rows of dev/stack.tsv, comments dropped.
stack_rows () { grep -v '^#' "${DEV_DIR}/stack.tsv"; }
stack_field () {  # KEY FIELD-NUMBER
  local v
  v="$(stack_rows | awk -F'\t' -v k="$1" -v n="$2" 'toupper($1)==toupper(k) {print $n}')"
  [ -n "${v}" ] || die "no stack key '$1' (see dev/stack status)"
  printf '%s\n' "${v}"
}
worktree_of () { printf '%s/%s\n' "${LIBMESH_WORKTREES}" "$1"; }  # BRANCH

# The laptop runs one MPI job or container build at a time, across every
# session on it.  SLOT_TOOL (in local.conf) is the command that arbitrates;
# it is called as:  SLOT_TOOL slot take --role R --what W --pid P --wait
#                   SLOT_TOOL slot free --pid P
# Without one, say so and carry on: a CI runner has nobody to collide with.
slot_take () {  # WHAT
  [ "${SLOT_SKIP:-0}" != 1 ] || return 0
  if [ -z "${SLOT_TOOL:-}" ]; then
    echo "dev: no SLOT_TOOL configured; not taking the laptop slot" >&2
    return 0
  fi
  echo "dev: taking the laptop slot for '$1' (waits while another job holds it)" >&2
  # shellcheck disable=SC2086
  ${SLOT_TOOL} slot take --role "${SLOT_ROLE:-libmesh}" --what "$1" --pid $$ --wait \
    || die "could not take the laptop slot"
  SLOT_HELD=1
}
slot_free () {
  [ "${SLOT_HELD:-0}" = 1 ] || return 0
  # shellcheck disable=SC2086
  ${SLOT_TOOL} slot free --pid $$ || true
  SLOT_HELD=0
}
