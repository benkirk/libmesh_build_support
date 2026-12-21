#!/usr/bin/env bash
# test/gate-check.sh -- the compatibility gate's rules, exercised without a build.
#
# Drives the real dev/gate_lib.py against a synthetic libMesh-shaped repository
# and synthetic result lists: every promise the gate makes is checked here, in
# seconds, with nothing but git.  Each case asserts the exit status AND the
# line that names the reason, so a case cannot pass for the wrong one.
set -euo pipefail

TOP="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
T="$(mktemp -d "${TMPDIR:-/tmp}/gate-check.XXXXXX")"
trap 'rm -rf "${T}"' EXIT
fail () { echo "FAIL: $*" >&2; exit 1; }
pass () { echo "ok    $*"; }
g () { git -c user.name=gate-check -c user.email=gate-check@example.invalid \
           -c init.defaultBranch=main -C "${T}/r" "$@"; }
lib () { python3 "${TOP}/dev/gate_lib.py" "$@"; }

# expect STATUS 'PATTERN' WHAT -- CMD...: status must match, output must hold PATTERN.
expect () {
  local want="$1" pat="$2" what="$3" out rc=0; shift 4
  out="$("$@" 2>&1)" || rc=$?
  [ "${rc}" = "${want}" ] || { echo "${out}" >&2; fail "${what}: exit ${rc}, expected ${want}"; }
  grep -qE -- "${pat}" <<<"${out}" || { echo "${out}" >&2; fail "${what}: no line matching '${pat}'"; }
  pass "${what}"
}

#------------------------------------------------------------------------------
# A libMesh-shaped base: a core file, a listed core file, a test, an example,
# the generated and build-list files, and the document the gate reads.
mkdir -p "${T}/r" && git -c init.defaultBranch=main init -q "${T}/r"
cd "${T}/r"
mkdir -p src/mesh include/mesh tests/mesh examples/intro doc/structured_mesh
echo 'void core () {}'    > src/mesh/elem.C
echo 'void listed () {}'  > src/mesh/unstructured_mesh.C
echo 'void t () {}'       > tests/mesh/old_test.C
echo 'int main () {}'     > examples/intro/ex1.C
echo '# generated'        > Makefile.in
echo 'generated'          > configure
echo 'a.h'                > include/include_HEADERS
printf 'unit_tests_sources = \\\n  mesh/old_test.C\n' > tests/Makefile.am
cat > doc/structured_mesh/compatibility.md <<'DOC'
| PR | Existing files | Change |
|---|---|---|
| A1 | `src/mesh/unstructured_mesh.C` | split find_neighbors |
| A1 | `src/mesh/mesh_gen*.C` | expose a helper |
| A3 | none | |
DOC
g add -A && g commit -q -m base && g branch base

branch () { g checkout -q -B "$1" base; }
commit () { g add -A && g commit -q -m "$1"; }
P () { lib policy "${T}/r" "$@"; }

branch clean
echo 'class C {};' > include/mesh/cartesian_mesh.h
echo 'void n () {}' > tests/mesh/cartesian_mesh_test.C
echo '# regenerated' > Makefile.in; echo 'regenerated' > configure
printf 'a.h\ncartesian_mesh.h\n' > include/include_HEADERS
printf 'unit_tests_sources = \\\n  mesh/cartesian_mesh_test.C \\\n  mesh/old_test.C\n' > tests/Makefile.am
echo 'void listed () {} void child_pass () {}' > src/mesh/unstructured_mesh.C
commit "new files, generated files, a build list, a listed edit"
expect 0 '0 failure\(s\), 1 listed' "new, generated, build-list and listed changes pass" -- P A1 base clean
expect 0 'note  src/mesh/unstructured_mesh.C: modified, as listed' "a listed edit is reported, not failed" -- P A1 base clean
expect 1 'unstructured_mesh.C: modified, and not on A3' "the same edit fails for a key that lists none" -- P A3 base clean
expect 1 'no row for B9' "a key with no row fails" -- P B9 base clean

branch core
echo 'void core () { int x; }' > src/mesh/elem.C; commit "unlisted core edit"
expect 1 'src/mesh/elem.C: modified, and not on A1' "an unlisted core edit fails" -- P A1 base core

branch oldtest
echo 'void t () { /* loosened */ }' > tests/mesh/old_test.C; commit "edit an existing test"
expect 1 'tests/mesh/old_test.C: modified. Existing tests' "an edited existing test fails" -- P A1 base oldtest

branch oldex
echo 'int main () { return 0; }' > examples/intro/ex1.C; commit "edit an existing example"
expect 1 'examples/intro/ex1.C: modified. Existing tests' "an edited existing example fails" -- P A1 base oldex

branch gone
g rm -q tests/mesh/old_test.C; commit "delete an existing test"
expect 1 'tests/mesh/old_test.C: deleted' "a deleted existing test fails" -- P A1 base gone

branch moved
g mv src/mesh/elem.C src/mesh/element.C; commit "rename a core file"
expect 1 'src/mesh/elem.C: renamed' "a renamed core file fails" -- P A1 base moved

branch shrunk
printf 'unit_tests_sources =\n' > tests/Makefile.am; commit "drop a test from the build list"
expect 1 'tests/Makefile.am: a build list may only gain lines' "a build list that loses a line fails" -- P A1 base shrunk

branch widened
# shellcheck disable=SC2016
sed -i.bak 's/| A3 | none |/| A3 | `src\/mesh\/elem.C` |/' doc/structured_mesh/compatibility.md && rm -f doc/structured_mesh/compatibility.md.bak
echo 'void core () { int y; }' > src/mesh/elem.C; commit "widen the list and use it"
expect 0 "A3's own row changed in this branch" "widening the list passes but is called out" -- P A3 base widened

branch glob
echo 'void h () {}' > src/mesh/mesh_generation.C; commit "add"; g branch -f base2 glob
echo 'void h () { }' > src/mesh/mesh_generation.C; commit "edit a file matched by a pattern"
expect 0 'mesh_generation.C: modified, as listed' "a pattern on the row matches" -- P A1 base2 glob

#------------------------------------------------------------------------------
# Result lists: no new failures against the baseline, not zero failures.
B="${T}/base.tsv"; H="${T}/head.tsv"
printf 'PASS\ttests/a\nPASS\ttests/b\nFAIL\texamples/known\nSKIP\texamples/skipped\n' > "${B}"
R () { lib results "${B}" "${H}"; }

printf 'PASS\ttests/a\nPASS\ttests/b\nFAIL\texamples/known\nSKIP\texamples/skipped\nPASS\ttests/new\n' > "${H}"
expect 0 '0 failure\(s\) against the baseline; 1 known' "a known failure does not fail the gate" -- R
printf 'PASS\ttests/a\nFAIL\ttests/b\nFAIL\texamples/known\nSKIP\texamples/skipped\n' > "${H}"
expect 1 'newly failing: tests/b \(FAIL\)' "a new failure fails" -- R
printf 'PASS\ttests/a\nFAIL\texamples/known\nSKIP\texamples/skipped\n' > "${H}"
expect 1 'missing now: tests/b' "a test that stopped running fails" -- R
printf 'PASS\ttests/a\nPASS\ttests/b\nFAIL\texamples/known\nSKIP\texamples/skipped\nFAIL\ttests/new\n' > "${H}"
expect 1 'new test does not pass: tests/new' "a failing new test fails" -- R
printf 'PASS\ttests/a\nPASS\ttests/b\nPASS\texamples/known\nSKIP\texamples/skipped\n' > "${H}"
expect 0 'fails in the baseline, passes now: examples/known' "a fixed test is reported" -- R
: > "${T}/empty.tsv"
expect 1 'lists no tests' "an empty baseline fails rather than passing everything" -- lib results "${T}/empty.tsv" "${H}"

#------------------------------------------------------------------------------
# Prose the branch adds, through the same module the repository's own gate uses.
cd "${T}/r"; branch prose
w="neighb""our"
printf '// upstream %s text\nvoid core () {}\n' "${w}" > src/mesh/elem.C; commit "context"; g branch -f base3 prose
printf '// upstream %s text\n// the %s by formula\nvoid core () {}\nint %s_count;\n' "${w}" "${w}" "${w}" > src/mesh/elem.C; commit "add prose"
expect 1 "British spelling: '${w}'" "a British spelling in an added comment fails" -- \
  bash -c "git -C '${T}/r' diff base3 prose | python3 '${TOP}/.github/scripts/check_prose.py' --added-lines"
expect 1 '1 finding' "and only the added comment is judged: not the identifier, not upstream's line beside it" -- \
  bash -c "git -C '${T}/r' diff base3 prose | python3 '${TOP}/.github/scripts/check_prose.py' --added-lines"

#------------------------------------------------------------------------------
# The driver itself, end to end, parts 1 and 2: its EXIT STATUS is the gate.
# A driver that printed the failures and exited 0 would pass every case above.
g branch -f structured-mesh base
g branch -f structured-mesh-a1-cartesian clean
g checkout -q --detach base
git -C "${T}/r" worktree add -q "${T}/wt/structured-mesh-a1-cartesian" structured-mesh-a1-cartesian
D () { LIBMESH_RUNS="${T}/runs" LIBMESH_WORKTREES="${T}/wt" LIBMESH_CHECKOUT="${T}/r" \
       bash "${TOP}/dev/gate" "$@"; }
expect 0 '^GATE: pass' "dev/gate passes a clean branch" -- D -k A1 --policy-only
g -C "${T}/wt/structured-mesh-a1-cartesian" reset -q --hard core
expect 1 '^GATE: FAIL' "dev/gate exits non-zero on a policy failure" -- D -k A1 --policy-only
g checkout -q -B prose-only clean
printf '// the %s of a cell, by formula\nclass C {};\n' "${w}" > include/mesh/cartesian_mesh.h; commit "British prose in a new file"
g checkout -q --detach base
g -C "${T}/wt/structured-mesh-a1-cartesian" reset -q --hard prose-only
expect 1 'diff policy for A1 against structured-mesh: 0 failure' "that branch is clean by the diff policy" -- D -k A1 --policy-only
expect 1 '^GATE: FAIL' "dev/gate exits non-zero on a prose failure" -- D -k A1 --policy-only
ls "${T}/runs/results"/gate-A1-*.md >/dev/null || fail "dev/gate kept no report"
pass "dev/gate keeps its report in the exchange directory"

#--- the result list read from a serial 'make check' log ------------------------
# libMesh's tests all report as "run.sh" or "run_unit_tests.sh"; the directory
# is what tells them apart, and it comes from make's own lines.
export BDIR=/b
eval "$(sed -n '/^parse_check_log () {/,/^}/p' "${TOP}/dev/in-container.sh")"
got="$(parse_check_log <<'LOG'
make: Entering directory '/b'
make[1]: Entering directory '/b/contrib/timpi/test'
PASS: run_unit_tests.sh
make[1]: Leaving directory '/b/contrib/timpi/test'
make[1]: Entering directory '/b/tests'
make[2]: Entering directory '/b/tests'
FAIL: run_unit_tests.sh
make[2]: Leaving directory '/b/tests'
make[1]: Leaving directory '/b/tests'
make[1]: Entering directory '/b/examples/introduction/introduction_ex1'
 PASS: indented output of the example itself is not a result
PASS: run.sh
make[1]: Leaving directory '/b/examples/introduction/introduction_ex1'
SKIP: top.sh
make: Leaving directory '/b'
LOG
)"
want="$(printf 'PASS\tcontrib/timpi/test/run_unit_tests.sh\nPASS\texamples/introduction/introduction_ex1/run.sh\nFAIL\ttests/run_unit_tests.sh\nSKIP\ttop.sh')"
[ "${got}" = "${want}" ] || { printf 'got:\n%s\nwant:\n%s\n' "${got}" "${want}" >&2; fail "results are attributed to their directories"; }
pass "a check log becomes one result per test, named by its directory"

# make prints physical paths, so a build directory behind a symlink must give
# the same names.
mkdir -p "${T}/real/b"; ln -s "${T}/real" "${T}/link"
real="$(cd "${T}/real/b" && pwd -P)"
export BDIR="${T}/link/b"
got="$(printf "make[1]: Entering directory '%s/tests'\nPASS: run_unit_tests.sh\nmake[1]: Leaving directory '%s/tests'\n" "${real}" "${real}" | parse_check_log)"
[ "${got}" = "$(printf 'PASS\ttests/run_unit_tests.sh')" ] || { printf 'got:\n%s\n' "${got}" >&2; fail "a symlinked build directory is dropped from the names"; }
pass "a build directory behind a symlink gives the same names"

echo "gate-check: all cases passed"
