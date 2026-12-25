#!/usr/bin/env bash
# test/team-check.sh -- dev/team's dry run, with gh stubbed: what each role is
# started with, for each kind of seed.  Starts nothing.
set -euo pipefail
TOP="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
T="$(mktemp -d "${TMPDIR:-/tmp}/team-check.XXXXXX")"
trap 'rm -rf "${T}"' EXIT
fail () { echo "FAIL: $*" >&2; exit 1; }
pass () { echo "ok    $*"; }

# A fork where 5 is a pull request and 6 is an issue.
mkdir -p "${T}/bin"
cat > "${T}/bin/gh" <<'STUB'
#!/usr/bin/env bash
case "$1 $2 $3" in "pr view 5"|"issue view 6") exit 0 ;; *) exit 1 ;; esac
STUB
chmod +x "${T}/bin/gh"
team () { PATH="${T}/bin:${PATH}" LIBMESH_RUNS="${T}/runs" bash "${TOP}/dev/team" --dry-run "$@"; }
section () { awk -v r="--- $1" '$0==r {p=1; next} /^--- / {p=0} p'; }   # ROLE, from stdin
has () { grep -qF -- "$2" <<<"$1" || { echo "$1" >&2; fail "$3"; }; }
hasnt () { ! grep -qF -- "$2" <<<"$1" || { echo "$1" >&2; fail "$3"; }; }

out="$(team up)"
[ "$(grep -c '^--- ' <<<"${out}")" = 3 ] || fail "three roles are started"
o="$(section orchestrator <<<"${out}")"; r="$(section reviewer <<<"${out}")"; e="$(section experiments <<<"${out}")"
has "${o}" '--name libmesh\ orchestrator --remote-control libmesh\ orchestrator --model opus --effort high' "orchestrator defaults"
has "${r}" '--name libmesh\ reviewer --remote-control libmesh\ reviewer --model fable --effort medium' "reviewer defaults"
has "${e}" '--name libmesh\ experiments --remote-control libmesh\ experiments --model sonnet --effort medium' "experiments defaults"
has "${o}" 'Load the libmesh-orchestrator skill' "the kickoff names the role's skill"
has "${o}" 'Nothing new was handed to you' "no seed: the orchestrator resumes"
hasnt "${o}" '--permission-mode' "no permission mode unless asked"
pass "no seed: three roles, table defaults, each resumes"

out="$(team up 6)"
has "$(section orchestrator <<<"${out}")" 'Start from issue 6' "an issue goes to the orchestrator"
has "$(section reviewer <<<"${out}")" 'Nothing new was handed to you' "an issue does not go to the reviewer"
pass "an issue seeds the orchestrator only"

out="$(team up '#5')"
has "$(section orchestrator <<<"${out}")" 'Start from pull request 5' "a pull request goes to the orchestrator"
has "$(section reviewer <<<"${out}")" 'Review pull request 5' "a pull request goes to the reviewer"
has "$(section experiments <<<"${out}")" 'Nothing new was handed to you' "a pull request does not go to experiments"
pass "a pull request seeds the orchestrator and the reviewer"

echo "notes" > "${T}/HANDOFF.md"
out="$(team up "${T}/HANDOFF.md")"
# By absolute path, since the session starts in the repository root.
has "$(section orchestrator <<<"${out}")" "/HANDOFF.md: read it before anything" "a file goes to the orchestrator"
( cd "${T}" && out="$(team up HANDOFF.md)" && has "$(section orchestrator <<<"${out}")" "handoff document /" "a relative path is made absolute" )
pass "a handoff document seeds the orchestrator"

if team up "${T}/no-such-file" >/dev/null 2>&1; then fail "a missing handoff path must be an error"; fi
if team up 99 >/dev/null 2>&1; then fail "a number that is neither issue nor pull request must be an error"; fi
pass "a missing file and an unknown number are errors"

out="$(LIBMESH_TEAM_REVIEWER_MODEL=opus LIBMESH_TEAM_EXPERIMENTS_EFFORT=low LIBMESH_TEAM_PERMISSION_MODE=auto team up)"
has "$(section reviewer <<<"${out}")" '--model opus --effort medium --permission-mode auto' "a model override, and the shared permission mode"
has "$(section experiments <<<"${out}")" '--model sonnet --effort low --permission-mode auto' "an effort override"
pass "cells are overridable; one permission mode for all three"

out="$(team tabs)"
[ "$(grep -c '^--- ' <<<"${out}")" = 3 ] || fail "one tab per role"
has "$(section reviewer <<<"${out}")" "tab 'libmesh reviewer': exec ${TOP}/dev/team view reviewer" "a tab attaches its role's view"
pass "tabs: one Terminal tab per role, each attached to its own view"

[ ! -e "${T}/runs" ] || fail "a dry run wrote to the exchange directory"
pass "a dry run writes nothing"
echo "team-check: all cases passed"
