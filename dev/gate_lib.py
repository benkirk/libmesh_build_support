#!/usr/bin/env python3
"""The parts of the compatibility gate that need no build.

    gate_lib.py policy  WORKTREE KEY BASE [HEAD]
        The diff policy.  Between the merge base of BASE and HEAD, and HEAD:
        a new file is always fine; a change to a file that already existed
        must be in one of three classes, or it fails.
          listed     on KEY's row of doc/structured_mesh/compatibility.md,
                     read from HEAD, so the document is the single source
          generated  written by a tool: configure, Makefile.in, the header
                     and source lists
          build list where a new file is registered by hand; may only gain
                     lines
        A change to an existing test or example fails by its own rule, since
        those are the contract.

    gate_lib.py results BASELINE.tsv HEAD.tsv
        Compares two result lists ("RESULT<TAB>test" per line).  Fails on a
        test that passes in the baseline and does not pass at HEAD, or is
        gone.  A test that fails in both is reported and does not fail: the
        gate is no new failures, not zero failures.

Exit status 0 clean, 1 findings, 2 usage or git error.
"""
import fnmatch
import re
import subprocess
import sys

COMPAT_DOC = "doc/structured_mesh/compatibility.md"

# Written by ./bootstrap and the rebuild_*.sh scripts.
GENERATED = (
    "configure", "aclocal.m4", "Makefile.in", "*/Makefile.in",
    "include/include_HEADERS", "src/libmesh_SOURCES",
    "include/libmesh/Makefile.am", "build-aux/*", "m4/libtool.m4",
    "m4/lt*.m4",
)
# Edited by hand to register a new source, test or example.
BUILD_LISTS = ("configure.ac", "tests/Makefile.am", "examples/Makefile.am")
# The design itself travels with the code that needs it changed.
OURS = ("doc/structured_mesh/*",)
CONTRACT = ("tests/*", "examples/*")


def matches(path, patterns):
    return any(fnmatch.fnmatchcase(path, p) for p in patterns)


def git(worktree, *args):
    r = subprocess.run(("git", "-C", worktree) + args, capture_output=True,
                       text=True)
    if r.returncode != 0:
        sys.stderr.write(r.stderr)
        sys.exit(2)
    return r.stdout


def allowed_for(key, doc):
    """Path patterns on KEY's rows of the 'may touch' table.

    A row is '| KEY | `path`, `path` | what changes |'.  Paths are the
    back-ticked items of the second cell; a cell that says none lists none.
    Returns None when the table has no row for KEY at all.
    """
    patterns, seen = [], False
    for line in doc.splitlines():
        cells = [c.strip() for c in line.strip().strip("|").split("|")]
        if len(cells) < 2 or cells[0].upper() != key.upper():
            continue
        seen = True
        patterns += re.findall(r"`([^`]+)`", cells[1])
    return patterns if seen else None


def policy(worktree, key, base, head="HEAD"):
    mb = git(worktree, "merge-base", base, head).strip()
    doc = subprocess.run(("git", "-C", worktree, "show",
                          "%s:%s" % (head, COMPAT_DOC)),
                         capture_output=True, text=True)
    if doc.returncode != 0:
        print("FAIL  %s is not in %s: the gate has no list to read"
              % (COMPAT_DOC, head))
        return 1
    listed = allowed_for(key, doc.stdout)
    if listed is None:
        print("FAIL  %s has no row for %s" % (COMPAT_DOC, key))
        return 1

    fails, notes = [], []
    out = git(worktree, "diff", "--name-status", "-M", "-z", mb, head)
    fields = out.split("\0")
    i = 0
    while i < len(fields) and fields[i]:
        status = fields[i]
        if status[0] in "RC":
            old, new = fields[i + 1], fields[i + 2]
            i += 3
        else:
            old = new = fields[i + 1]
            i += 2
        if status[0] in "AC":
            continue                      # a new file: unrestricted
        path = old                        # the file that already existed
        what = {"M": "modified", "D": "deleted", "R": "renamed",
                "T": "type changed"}.get(status[0], status)
        if matches(path, OURS) or matches(path, GENERATED):
            continue
        if matches(path, BUILD_LISTS):
            removed = [l for l in git(worktree, "diff", "-U0", mb, head,
                                      "--", path).splitlines()
                       if l.startswith("-") and not l.startswith("---")]
            if status[0] != "M" or removed:
                fails.append("%s: a build list may only gain lines (%s, %d "
                             "line(s) removed)" % (path, what, len(removed)))
            continue
        if matches(path, listed):
            notes.append("%s: %s, as listed for %s" % (path, what, key))
            continue
        if matches(path, CONTRACT):
            fails.append("%s: %s. Existing tests and examples are the "
                         "contract and are not edited" % (path, what))
        else:
            fails.append("%s: %s, and not on %s's row of %s"
                         % (path, what, key, COMPAT_DOC))

    if git(worktree, "diff", "--name-only", mb, head, "--", COMPAT_DOC):
        before = subprocess.run(("git", "-C", worktree, "show",
                                 "%s:%s" % (mb, COMPAT_DOC)),
                                capture_output=True, text=True)
        was = allowed_for(key, before.stdout) if before.returncode == 0 else None
        if was is not None and sorted(was) != sorted(listed):
            notes.append("%s: %s's own row changed in this branch (was %s); "
                         "that needs sign-off" % (COMPAT_DOC, key,
                                                  ", ".join(was) or "none"))
    for n in notes:
        print("note  " + n)
    for f in fails:
        print("FAIL  " + f)
    print("diff policy for %s against %s: %d failure(s), %d listed change(s)"
          % (key, base, len(fails), len(notes)))
    return 1 if fails else 0


PASSING = ("PASS", "XFAIL", "SKIP")


def read_results(path):
    out = {}
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.rstrip("\n")
            if line and "\t" in line:
                r, t = line.split("\t", 1)
                out[t] = r
    return out


def results(baseline_path, head_path):
    base, head = read_results(baseline_path), read_results(head_path)
    if not base:
        print("FAIL  the baseline %s lists no tests" % baseline_path)
        return 1
    new_fail, gone, known, fixed = [], [], [], []
    for t, r in sorted(base.items()):
        h = head.get(t)
        if r in PASSING:
            if h is None:
                gone.append(t)
            elif h not in PASSING:
                new_fail.append("%s (%s)" % (t, h))
        elif h is not None and h in PASSING:
            fixed.append(t)
        else:
            known.append(t)
    added = sorted(set(head) - set(base))
    added_bad = ["%s (%s)" % (t, head[t]) for t in added
                 if head[t] not in PASSING]
    for label, items in (("FAIL  newly failing", new_fail),
                         ("FAIL  ran in the baseline, missing now", gone),
                         ("FAIL  new test does not pass", added_bad),
                         ("note  fails in the baseline too", known),
                         ("note  fails in the baseline, passes now", fixed)):
        for it in items:
            print("%s: %s" % (label, it))
    bad = len(new_fail) + len(gone) + len(added_bad)
    print("results: %d test(s) at head, %d new; %d failure(s) against the "
          "baseline; %d known failure(s)" % (len(head), len(added), bad,
                                             len(known)))
    return 1 if bad else 0


if __name__ == "__main__":
    a = sys.argv[1:]
    if len(a) in (4, 5) and a[0] == "policy":
        sys.exit(policy(*a[1:]))
    if len(a) == 3 and a[0] == "results":
        sys.exit(results(a[1], a[2]))
    sys.stderr.write(__doc__)
    sys.exit(2)
