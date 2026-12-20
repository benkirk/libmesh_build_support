#!/usr/bin/env python3
"""Prose rules for this repo: American spelling, no changelog phrasing, and
line budgets for the documents that have one.

Prose means markdown, comments and docstrings. Identifiers, string literals,
back-ticked text and fenced code are never read, so no rule here can demand a
rename or a source change.

    check_prose.py                 scan the tracked files of this repo
    check_prose.py --self-test     prove the rules on built-in samples
    check_prose.py --added-lines   read a unified diff on stdin and judge only
                                   the prose it adds (dev/gate uses this on a
                                   libMesh branch, whose existing text is
                                   upstream's)

Emits ::error file=,line= so a finding lands on its line in the PR view.
"""
import ast
import io
import os
import re
import subprocess
import sys
import tokenize

# ---------------------------------------------------------------------------
# What is scanned
# ---------------------------------------------------------------------------

HASH_SUFFIXES = (".sh", ".mk", ".yml", ".yaml", ".example", ".in", ".env",
                 ".conf", ".toml", ".cfg")
HASH_NAMES = ("Makefile",)
HASH_PREFIXES = ("Dockerfile",)
C_SUFFIXES = (".C", ".h", ".c", ".cc", ".cpp", ".hpp", ".cxx")

# Dated records are kept as written.  Patches and lock files are other
# people's text.  This file names the words and phrases it bans.
RECORDS = ("docs/plans/implemented/", "ARCHIVE.md")
EXEMPT_SUFFIXES = (".patch", ".lock")
EXEMPT_FILES = {".github/scripts/check_prose.py", "LICENSE"}

# Raise a budget only deliberately, here.
LINE_BUDGETS = {
    "CLAUDE.md": 60,
    "docs/LIBMESH-DEV.md": 150,
    ".claude/skills/libmesh-orchestrator/SKILL.md": 150,
    ".claude/skills/libmesh-reviewer/SKILL.md": 150,
    ".claude/skills/libmesh-experiments/SKILL.md": 150,
    ".claude/skills/libmesh-contrib/SKILL.md": 120,
}

FENCE = re.compile(r"^\s*(```|~~~)")
INLINE_CODE = re.compile(r"`[^`]*`")
URL = re.compile(r"[a-z][a-z0-9+.-]*://\S+")
HASH_COMMENT = re.compile(r"^\s*#")
C_LINE = re.compile(r"//(.*)$")
C_BLOCK = re.compile(r"/\*.*?\*/", re.S)


def kind(path):
    base = os.path.basename(path)
    if path.endswith(".md"):
        return "md"
    if path.endswith(".py"):
        return "py"
    if path.endswith(C_SUFFIXES):
        return "c"
    if (path.endswith(HASH_SUFFIXES) or base in HASH_NAMES
            or base.startswith(HASH_PREFIXES)):
        return "hash"
    return None


def exempt(path):
    return (path.startswith(RECORDS) or path in RECORDS
            or path.endswith(EXEMPT_SUFFIXES) or path in EXEMPT_FILES)


def _clean(line):
    """Drop what is code even inside prose: back-ticked spans and URLs."""
    return URL.sub("", INLINE_CODE.sub("", line))


def _markdown(text):
    out, fenced = [], False
    for n, line in enumerate(text.splitlines(), 1):
        if FENCE.match(line):
            fenced = not fenced
            continue
        if not fenced:
            out.append((n, line))
    return out


def _python(text):
    keep = set()
    try:
        for node in ast.walk(ast.parse(text)):
            if not isinstance(node, (ast.Module, ast.ClassDef,
                                     ast.FunctionDef, ast.AsyncFunctionDef)):
                continue
            body = getattr(node, "body", None)
            if (body and isinstance(body[0], ast.Expr)
                    and isinstance(body[0].value, ast.Constant)
                    and isinstance(body[0].value.value, str)):
                keep.update(range(body[0].lineno, body[0].end_lineno + 1))
    except SyntaxError:
        pass
    try:
        for tok in tokenize.generate_tokens(io.StringIO(text).readline):
            if tok.type == tokenize.COMMENT:
                keep.add(tok.start[0])
    except (tokenize.TokenError, IndentationError, SyntaxError):
        pass
    return [(n, l) for n, l in enumerate(text.splitlines(), 1) if n in keep]


def _c(text):
    """Lines inside /* */, and the text after // on any other line."""
    blanked = C_BLOCK.sub(lambda m: "\n" * m.group(0).count("\n"), text)
    original, stripped = text.splitlines(), blanked.splitlines()
    out = []
    for n, line in enumerate(original, 1):
        if n > len(stripped) or stripped[n - 1] != line:
            out.append((n, line))
        else:
            m = C_LINE.search(line)
            if m:
                out.append((n, m.group(1)))
    return out


def prose_lines(path, text):
    """(line number, prose) for every line a rule may judge."""
    k = kind(path)
    if k == "md":
        lines = _markdown(text)
    elif k == "py":
        lines = _python(text)
    elif k == "c":
        lines = _c(text)
    elif k == "hash":
        # Only when '#' starts the line.  A trailing comment sits beside a
        # value, and the value is code.
        lines = [(n, l) for n, l in enumerate(text.splitlines(), 1)
                 if HASH_COMMENT.match(l)]
    else:
        lines = []
    return [(n, _clean(l)) for n, l in lines]


def added_prose(diff):
    """(path, line number, prose) for the prose lines a unified diff adds.

    A lone added line has no block-comment context, so a C comment is
    recognized by its own shape: text after //, or a line that starts with
    '/*' or '*'.
    """
    out, path, n = [], None, 0
    for raw in diff.splitlines():
        if raw.startswith("+++ "):
            path = raw[6:] if raw.startswith("+++ b/") else None
            continue
        m = re.match(r"@@ -\S+ \+(\d+)", raw)
        if m:
            n = int(m.group(1))
            continue
        if path is None or raw.startswith(("---", "diff ", "index ")):
            continue
        if raw.startswith("+"):
            line, k = raw[1:], kind(path)
            prose = None
            if k == "md":
                prose = line
            elif k in ("hash", "py") and HASH_COMMENT.match(line):
                prose = line
            elif k == "c":
                c = C_LINE.search(line)
                if c:
                    prose = c.group(1)
                elif re.match(r"\s*(/\*|\*)", line):
                    prose = line
            if prose is not None and not exempt(path):
                out.append((path, n, _clean(prose)))
            n += 1
        elif not raw.startswith("-"):
            n += 1
    return out


# ---------------------------------------------------------------------------
# The rules
# ---------------------------------------------------------------------------

# "analys" is deliberately absent: "analysis" is correct American English.
_ISE = r"(?:e|ed|es|ing|ation|ations|er|ers)"
BRITISH = re.compile(
    r"(?<![A-Za-z])(?:"
    r"modell(?:ed|ing)|labell(?:ed|ing)|cancell(?:ed|ing)|travell(?:ed|ing)"
    r"|signall(?:ed|ing)|totall(?:ed|ing)|fuell(?:ed|ing)|levell(?:ed|ing)"
    r"|artefacts?|behaviours?|honour(?:s|ed|ing|able)?|colours?|coloured"
    r"|favour(?:s|ed|ing|ite|able)?|labour(?:s|ed|ing)?"
    r"|neighbour(?:s|ing|hood)?"
    r"|centres?|licence|catalogues?|programmes?|judgement|defence|offence"
    r"|whilst|amongst|learnt|fulfil|grey|enquiry|sceptic(?:al|ism)?|mould"
    r"|aluminium|cheque|draught|manoeuvre|counsellor|enrolment|instil|distil"
    r"|skilful|spelt|spilt|burnt|dreamt|leapt"
    r"|(?:un)?(?:normalis|organis|initialis|serialis|optimis|recognis|summaris"
    r"|minimis|maximis|prioritis|customis|standardis|synchronis|utilis"
    r"|visualis|realis|characteris|emphasis|capitalis|centralis|generalis"
    r"|specialis|sanitis|materialis|authoris|memoris|finalis|parametris"
    r"|randomis|tokenis|categoris|apologis|familiaris|legitimis|marginalis"
    r"|neutralis|stabilis|deprioritis|parallelis|linearis|discretis"
    r"|regularis|vectoris|diagonalis|factoris)" + _ISE +
    r")(?![A-Za-z])",
    re.IGNORECASE)

# The verbs after "used to" are enumerated.  "used to <verb>" is also the
# purpose sense ("a helper used to build the query"), which is not history.
CHANGELOG = re.compile(
    r"successor to|the old behavio(?:u)?r|\bformerly\b"
    r"|\bused to (?:be|live|call|read|pass|sit|hold|do|get"
    r"|default|return|come|point|carry|take|say|fire|match|include|mean"
    r"|import|store|accept|emit|render|raise|require|treat|walk|write|set)\b"
    r"|\bwe used to\b|\brenamed from\b|\bin the old\b"
    r"|\bbefore PR ?#?\d+|\bas of PR\b"
    r"|this (?:comment|docstring) (?:originally|previously)"
    r"|\b(?:an?|the) (?:earlier|previous|prior) "
    r"(?:version|revision|iteration|spelling|implementation)\b"
    r"|\b(?:it|this|that) was (?:originally|previously|formerly|once)"
    r"|\bwe (?:now|once)\b"
    r"|\bbefore (?:this|that) (?:change|commit|PR|fix|refactor)\b",
    re.IGNORECASE)

RULES = (("British spelling", BRITISH), ("changelog phrasing", CHANGELOG))


def judge(path, numbered, rules=RULES):
    """Findings as (path, line, rule name, matched text)."""
    return [(path, n, name, m.group(0))
            for n, line in numbered
            for name, rx in rules
            for m in rx.finditer(line)]


def report(findings):
    for path, n, name, word in findings:
        print("::error file=%s,line=%d::%s: %r" % (path, n, name, word))
    return len(findings)


# ---------------------------------------------------------------------------
# Modes
# ---------------------------------------------------------------------------

def scan_repo(only_spelling=False):
    files = subprocess.run(["git", "ls-files", "-z"], capture_output=True,
                           text=True, check=True).stdout.split("\0")
    rules = RULES[:1] if only_spelling else RULES
    findings, over = [], 0
    for f in files:
        if not f or exempt(f) or kind(f) is None or not os.path.isfile(f):
            continue
        try:
            text = open(f, encoding="utf-8").read()
        except UnicodeDecodeError:
            continue
        findings += judge(f, prose_lines(f, text), rules)
        budget = LINE_BUDGETS.get(f)
        n = text.count("\n")
        if budget is not None and n > budget:
            print("::error file=%s::%d lines, over its budget of %d"
                  % (f, n, budget))
            over += 1
    bad = report(findings) + over
    print("check_prose: %d finding(s)" % bad)
    return 1 if bad else 0


def scan_added():
    findings = []
    for path, n, prose in added_prose(sys.stdin.read()):
        findings += judge(path, [(n, prose)])
    bad = report(findings)
    print("check_prose: %d finding(s) in added prose" % bad)
    return 1 if bad else 0


def self_test():
    b = "col" + "our"            # assembled, so this file stays clean
    was = "this " + "used to be" + " a list"
    cases = [
        # (path, text, expected finding count)
        ("a.md", "The %s is wrong.\n" % b, 1),
        ("a.md", "The `%s` key is an identifier.\n" % b, 0),
        ("a.md", "```\n%s = 1\n```\n" % b, 0),
        ("a.md", "See https://example.org/%s for more.\n" % b, 0),
        ("a.sh", "# the %s of the output\necho ok\n" % b, 1),
        ("a.sh", "%s=1   # trailing comments sit beside code\n" % b, 0),
        ("a.py", "# %s\nx = 1\n" % b, 1),
        ("a.py", "x = '%s'\n%s_map = {}\n" % (b, b), 0),
        ("a.py", 'def f():\n    """The %s."""\n' % b, 1),
        ("a.C", "int %s; // the %s\n" % (b, b), 1),
        ("a.C", "/* the\n * %s\n */\nint x;\n" % b, 1),
        ("a.C", 'const char * s = "%s";\n' % b, 0),
        ("a.md", "Note: %s.\n" % was, 1),
        ("a.md", "A helper used to build the query.\n", 0),
        ("a.md", "The analysis is unrecognized and canceled.\n", 0),
        ("a.md", "It is unrecognis" + "ed.\n", 1),
    ]
    failed = 0
    for path, text, want in cases:
        got = len(judge(path, prose_lines(path, text)))
        if got != want:
            failed += 1
            print("FAIL %s %r: %d finding(s), expected %d"
                  % (path, text, got, want))
    diff = ("diff --git a/src/x.C b/src/x.C\n--- a/src/x.C\n+++ b/src/x.C\n"
            "@@ -10,2 +10,4 @@\n"
            "   // upstream %s stays as it is\n"
            "+  // the %s of the new cell\n"
            "+  int %s = 0;\n"
            "   return;\n" % (b, b, b))
    got = [(p, n) for p, n, prose in added_prose(diff)
           if judge(p, [(n, prose)])]
    if got != [("src/x.C", 11)]:
        failed += 1
        print("FAIL added-lines: %r" % (got,))
    if not exempt("docs/plans/implemented/X.md") or exempt("docs/CI.md"):
        failed += 1
        print("FAIL exemptions")
    print("check_prose self-test: %s"
          % ("ok" if not failed else "%d failure(s)" % failed))
    return 1 if failed else 0


if __name__ == "__main__":
    arg = sys.argv[1] if len(sys.argv) > 1 else ""
    if arg == "--self-test":
        sys.exit(self_test())
    if arg == "--added-lines":
        sys.exit(scan_added())
    if arg in ("-h", "--help"):
        print(__doc__)
        sys.exit(0)
    sys.exit(scan_repo())
