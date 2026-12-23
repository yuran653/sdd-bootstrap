#!/usr/bin/env python3
"""Checks and searches the SDD documents. Run it anywhere inside the project.

check.py [--ci]                      all that must be true before a merge; --ci skips the test command
check.py find WORD...                requirements, changes and decisions that contain every word
check.py new change NAME             create changes/NAME.md
check.py new decision TITLE          create the next docs/decisions/NNN-title.md
check.py lock NAME [--reason TEXT]   prove the new tests fail, then freeze them
check.py index                       rewrite the three INDEX.md files
"""
import datetime
import hashlib
import os
import re
import subprocess
import sys
from fnmatch import fnmatchcase
from pathlib import Path

TEMPLATES = Path(__file__).resolve().parent.parent / "templates"
FOLDERS = ("specs", "changes", "docs/decisions")
REQ = re.compile(r"^### (R-([A-Za-z0-9_-]+)-\d+): (.+)$")
CRIT = re.compile(r"^- \*\*(R-[A-Za-z0-9_-]+-\d+)\.[a-z]+\*\* \[(verified|planned|untested: [^\]]+)\] \S")
RUN = re.compile(r"^\|" + 4 * r" *([^|\s]+) *\|" + " *$", re.M)


def die(message, code=1):
    print(message, file=sys.stderr)
    sys.exit(code)


def git(*args):
    r = subprocess.run(["git", "-c", "core.quotepath=off", *args], capture_output=True, text=True)
    if r.returncode:
        die("git %s failed: %s" % (" ".join(args), r.stderr.strip()))
    return r.stdout


def has_ref(ref):
    return subprocess.run(["git", "rev-parse", "-q", "--verify", ref + "^{commit}"], capture_output=True).returncode == 0


def merge_base():
    """The newest commit shared with the main branch, or None before the first commit."""
    if not has_ref("HEAD"):
        return None
    refs = [r for r in ("origin/HEAD", "origin/main", "origin/master", "main", "master") if has_ref(r)]
    if not refs:
        die("No main or master branch found to compare with.")
    bases = [git("merge-base", r, "HEAD").strip() for r in refs]
    return min(bases, key=lambda b: int(git("rev-list", "--count", b + "..HEAD")))


def changed_files(base):
    """Every path that differs from base, including uncommitted and new files."""
    new = git("ls-files", "--others", "--exclude-standard").splitlines()
    old = git("diff", "--name-only", "--no-renames", base).splitlines() if base else git("ls-files").splitlines()
    return sorted(set(old + new))


def quoted(value):
    """The values of '`a`, `b`'; [] when anything stands outside the backticks, so no path is lost silently."""
    return re.findall(r"`([^`]+)`", value) if re.fullmatch(r"`[^`]+`(\s*,\s*`[^`]+`)*", value.strip()) else []


def setting(name):
    """The backticked values on the '- NAME: `a`, `b`' line of AGENTS.md; [] for 'none'."""
    path = Path("AGENTS.md")
    m = re.search(r"^- %s: *(.+)$" % re.escape(name), path.read_text() if path.exists() else "", re.M)
    values = quoted(m.group(1)) if m else []
    if not m or "TODO:" in m.group(1) or not (values or m.group(1).strip() == "none"):
        die("AGENTS.md needs a line '- %s: `...`, `...`' with nothing outside the backticks, or 'none'." % name)
    return values


def matches(path, patterns):
    """True when a pattern names the path or its folder. A pattern like *.sql also matches in every folder."""
    path = os.path.normpath(path)
    for p in patterns + [p[3:] for p in patterns if p.startswith("**/")]:
        p = os.path.normpath(p).replace("[", "[[]")  # folders may be called [id]; only * and ? are special
        if p == "." or fnmatchcase(path, p) or fnmatchcase(path, p + "/*"):
            return True
        if "/" not in p and "*" in p and fnmatchcase(os.path.basename(path), p):
            return True
    return False


def is_code(path, test_paths):
    documents = ("specs/", "changes/", "docs/", ".agents/", ".claude/", ".github/")
    return not (path.startswith(documents) or path.endswith(".md") or matches(path, test_paths))


# --- documents ---------------------------------------------------------------


def documents(folder):
    return sorted(p for p in Path(folder).glob("*.md") if p.name != "INDEX.md")


def requirements(text):
    """{id: (title, full text)} for each '### R-...' block of a spec."""
    found, current = {}, None
    for line in text.splitlines():
        m = REQ.match(line)
        if m:
            current = m.group(1)
            found[current] = [m.group(3), []]
        elif re.match(r"^##? ", line):
            current = None
        if current:
            found[current][1].append(line)
    return {k: (title, "\n".join(lines).strip()) for k, (title, lines) in found.items()}


def changed_requirements(base):
    """[(id, old text or None, new text or None)] for every requirement that differs from base."""
    old, new = {}, {}
    for f in changed_files(base):
        if not re.fullmatch(r"specs/(?!INDEX\.md)[^/]+\.md", f):
            continue
        if base and git("ls-tree", "--name-only", base, "--", f):
            old.update(requirements(git("show", "%s:%s" % (base, f))))
        if Path(f).exists():
            new.update(requirements(Path(f).read_text()))
    pairs = [(i, old.get(i, (0, None))[1], new.get(i, (0, None))[1]) for i in sorted(set(old) | set(new))]
    return [p for p in pairs if p[1] != p[2]]


def field(text, name):
    m = re.search(r"^%s: *(.*)$" % re.escape(name), text, re.M)
    return m.group(1).strip() if m else ""


def section(text, title):
    m = re.search(r"^## %s\n(.*?)(?=^## |\Z)" % re.escape(title), text, re.M | re.S)
    return re.sub(r"<!--.*?-->", "", m.group(1), flags=re.S).strip() if m else ""


def load_change(name):
    path = Path("changes/%s.md" % name)
    if not path.is_file():
        die("No change file %s." % path)
    return path, path.read_text()


def approval_problem(text):
    if "TODO:" in text:
        return "still has a TODO:"
    if field(text, "Size") not in ("light", "full"):
        return "needs 'Size: light' or 'Size: full'"
    if not quoted(field(text, "Files")):
        return "needs 'Files:' with every path in backticks, separated by commas"
    if not re.fullmatch(r"\d{4}-\d\d-\d\d", field(text, "Approved")):
        return "is not approved: ask the user, then write the date after 'Approved:'"
    return None


def runs(text):
    """The rows of the Runs table: (date, work, model, result)."""
    return [r for r in RUN.findall(section(text, "Runs")) if r[0][0].isdigit()]


def settle(text, verdict, work=None):
    """Gives the pending runs (of one kind of work) a verdict. Returns the text and how many there were."""
    head, mark, table = text.partition("\n## Runs\n")
    rows = [r for r in RUN.finditer(table) if r.group(4) == "pending" and work in (None, r.group(2))]
    for r in rows:
        table = table.replace(r.group(0), "| %s | %s | %s | %s |" % (*r.groups()[:3], verdict))
    return head + mark + table, len(rows)


# --- commands ----------------------------------------------------------------


def write_indexes():
    """Rewrites the indexes and returns those that were out of date."""
    lines = {f: [] for f in FOLDERS}
    for p in documents("specs"):
        text = p.read_text()
        purpose = (section(text, "Purpose") or "no purpose yet").split("\n")[0]
        lines["specs"].append("- [%s](%s): %s" % (p.stem, p.name, purpose))
        lines["specs"] += ["  - %s %s" % (i, title) for i, (title, _) in requirements(text).items()]
    for p in sorted(documents("changes"), key=lambda p: (field(p.read_text(), "Date"), p.name), reverse=True):
        text = p.read_text()
        lines["changes"].append("- %s [%s](%s): %s" % (field(text, "Date"), p.stem, p.name, field(text, "Summary")))
    for p in documents("docs/decisions"):
        lines["docs/decisions"].append("- [%s](%s): Do not %s" % (p.stem[:3], p.name, field(p.read_text(), "Do not")))
    titles = ("Specs: what is true now", "Changes: what changed and why", "Decisions: do not")
    stale = []
    for folder, title in zip(FOLDERS, titles):
        text = "\n".join(["# " + title, "", "<!-- written by check.py index; do not edit -->", ""] + lines[folder]) + "\n"
        path = Path(folder, "INDEX.md")
        if not path.exists() or path.read_text() != text:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text)
            stale.append(str(path))
    return stale


def find(words):
    def hit(text):
        return all(w.lower() in text.lower() for w in words)

    blocks = [(p, i, r) for p in documents("specs") for i, r in requirements(p.read_text()).items() if hit(i + r[1])]
    for p, i, (title, text) in blocks:
        print("%s\n%s\n" % (p, text) if len(blocks) <= 5 else "%s  %s: %s" % (p, i, title))
    others = [(p, "Summary") for p in documents("changes")] + [(p, "Do not") for p in documents("docs/decisions")]
    others = [(p, name) for p, name in others if hit(p.read_text())]
    for p, name in others:
        print("%s  %s: %s" % (p, name, field(p.read_text(), name)))
    if not blocks and not others:
        die("Nothing contains: " + " ".join(words))


def new(kind, name):
    slug = re.sub(r"[^a-z0-9]+", "-", name.lower()).strip("-")
    if kind not in ("change", "decision") or not slug:
        die(__doc__)
    base = merge_base()
    number = "%03d" % (max([int(p.stem[:3]) for p in documents("docs/decisions") if p.stem[:3].isdigit()] or [0]) + 1)
    path = Path("changes/%s.md" % slug if kind == "change" else "docs/decisions/%s-%s.md" % (number, slug))
    if path.exists():
        die("%s exists already." % path)
    text = (TEMPLATES / (kind + ".md")).read_text()
    values = {"name": slug, "title": name, "number": number, "date": str(datetime.date.today()), "hash": (base or "none")[:10]}
    for key, value in values.items():
        text = text.replace("{{%s}}" % key, value)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)
    print(path)


def run_tests():
    """True when every test command passes."""
    commands, passed = setting("Test command"), True
    if not commands:
        die("AGENTS.md says there is no test command.")
    for command in commands:
        print("$ " + command, flush=True)
        r = subprocess.run(command, shell=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
        print("\n".join(r.stdout.splitlines()[-15:]))
        if r.returncode in (126, 127):
            die("The test command could not start.")
        passed = passed and r.returncode == 0
    return passed


def digest(files):
    h = hashlib.sha256()
    for f in files:
        h.update(f.encode() + b"\0" + (Path(f).read_bytes() if Path(f).is_file() else b"deleted") + b"\0")
    return h.hexdigest()[:12]


def lock(name, reason):
    path, text = load_change(name)
    problem = approval_problem(text)
    if problem:
        die("%s %s." % (path, problem))
    test_paths = setting("Test paths")
    changed = changed_files(merge_base())
    tests = [f for f in changed if matches(f, test_paths)]
    code = [f for f in changed if is_code(f, test_paths)]
    if not tests:
        die("No test file changed on this branch.")
    if code and not reason:
        die("Code changed already (%s), so failing tests prove nothing. To change frozen tests, give --reason." % code[0])
    frozen = digest(tests)
    if not code and run_tests():
        die("The tests pass without the code, so they do not show the change.")
    left = sorted(set(changed_files(merge_base())) - set(changed))
    if left or digest(tests) != frozen:
        die("The test run writes files that git does not ignore; add them to .gitignore: " + ", ".join(left or tests))
    value = "locked %s%s" % (digest(tests), " (changed after the code: %s)" % reason if reason else ", failed before the code")
    text, found = re.subn(r"^Tests:.*$", lambda _: "Tests: " + value, text, count=1, flags=re.M)
    if not found:
        die("%s has no 'Tests:' line." % path)
    path.write_text(settle(text, "pass", "tests")[0])
    print("%s: Tests: %s" % (path, value))
    if not code:
        print("Read the output above: the tests must fail because the behavior is missing.")


def check_specs(errors):
    seen = {}
    test_paths = setting("Test paths")
    for p in documents("specs"):
        text = p.read_text()
        if "TODO:" in text:
            errors.append("%s still has a TODO:" % p)
        for i, (_, block) in requirements(text).items():
            if "\n- **R-" not in block:
                errors.append("%s: %s has no criterion" % (p, i))
        lines, owner = text.splitlines(), None
        for n, line in enumerate(lines):
            m = REQ.match(line)
            if m:
                owner = m.group(1)
                if owner in seen:
                    errors.append("%s:%d: %s is also in %s" % (p, n + 1, owner, seen[owner]))
                seen[owner] = p
                if m.group(2) != p.stem:
                    errors.append("%s:%d: %s must be named R-%s-NN" % (p, n + 1, owner, p.stem))
            if (line.startswith("### ") and not m) or (line.startswith("- **R-") and not CRIT.match(line)):
                errors.append("%s:%d: does not follow the spec template" % (p, n + 1))
            m = CRIT.match(line)
            if not m:
                continue
            where = "%s:%d: %s" % (p, n + 1, line[4:].split("*")[0])
            if m.group(1) != owner:
                errors.append(where + " sits under " + str(owner))
            if m.group(2) == "planned":
                errors.append(where + " is still planned")
            if m.group(2) != "verified":
                continue
            rest = re.split(r"\n(?:\s*\n|- |#)", "\n" + "\n".join(lines[n + 1 :]))[0]
            found = re.search(r"^\s*Test:(.*)$", rest, re.M)
            # A test name may hold a comma, so only a comma before another path::name separates.
            for ref in re.split(r",\s*(?=\S+::)", found.group(1)) if found else [""]:
                ref = ref.strip(" `")
                file, _, test = ref.partition("::")
                test = re.sub(r"(?<=.)\[.*", "", test.split("::")[-1])  # without pytest's [parameters]
                if not test or not Path(file).is_file() or test not in Path(file).read_text():
                    errors.append("%s is verified, but its test '%s' does not exist" % (where, ref))
                elif not matches(file, test_paths):
                    errors.append("%s: %s is outside the Test paths of AGENTS.md" % (where, file))


def check_change(base, errors, warnings):
    """The branch rules. Returns True when there is code or a test to run."""
    test_paths = setting("Test paths")
    changed = changed_files(base)
    code = [f for f in changed if is_code(f, test_paths)]
    tests = [f for f in changed if matches(f, test_paths)]
    touched = changed_requirements(base)
    active = [Path(f) for f in changed if re.fullmatch(r"changes/(?!INDEX\.md)[^/]+\.md", f) and Path(f).exists()]
    active = [p for p in active if field(p.read_text(), "Size") != "imported"]  # history moved over from the old SDD
    if len(active) > 1:
        errors.append("One change per branch, found: " + ", ".join(p.stem for p in active))
    elif not active:
        if touched:
            errors.append("specs/ changed without a file in changes/")
        if len(code) > 2:
            warnings.append("%d code files changed without a file in changes/; a small fix has up to 2" % len(code))
    else:
        path, text = active[0], active[0].read_text()
        problem = approval_problem(text)
        if problem:
            errors.append("%s %s" % (path, problem))
        for i, _, _ in touched:
            if i not in section(text, "Before and after"):
                errors.append("%s: 'Before and after' does not mention %s" % (path, i))
        if code or tests:
            rows = runs(text)
            if any(r[3] == "pending" for r in rows):
                errors.append("%s: a run is still pending" % path)
            elif not rows or rows[-1][1:4:2] != ("review", "pass"):
                errors.append("%s: the last run must be a review that passed" % path)
        if (tests or field(text, "Tests").startswith("locked ")) and "locked " + digest(tests) not in field(text, "Tests"):
            errors.append("%s: the tests are not the locked ones (check.py lock %s)" % (path, path.stem))
        allowed = quoted(field(text, "Files"))
        outside = [f for f in code if not matches(f, allowed)]
        if outside:
            warnings.append("changed outside 'Files' of %s: %s" % (path, ", ".join(outside)))
        commits = git("log", "--no-merges", "--format=%h%x09%(trailers:key=Change,valueonly,separator=%x20)", base + "..HEAD")
        missing = [c.split("\t")[0] for c in commits.splitlines() if c.split("\t")[1].strip() != path.stem]
        if missing:
            warnings.append("commits without 'Change: %s': %s" % (path.stem, " ".join(missing)))
    for line in git("diff", "--numstat", "--diff-filter=M", base, "--", "specs").splitlines():
        added, removed, f = line.split("\t")
        if f != "specs/INDEX.md" and removed == "0" and added != "0":
            warnings.append("%s only grew: is there an existing requirement to edit instead?" % f)
    return bool(code or tests)


def check(ci):
    errors, warnings = [], []
    stale = write_indexes()
    if stale and ci:
        errors.append("out of date, run check.py index: " + ", ".join(stale))
    elif stale:
        print("Rewrote " + ", ".join(stale))
    for name in ("Test command", "Test paths", "Sensitive paths"):
        setting(name)
    if "TODO:" in Path("AGENTS.md").read_text():
        warnings.append("AGENTS.md still has a TODO:")
    check_specs(errors)
    for p in documents("docs/decisions"):
        if "TODO:" in p.read_text() or not field(p.read_text(), "Do not"):
            errors.append("%s is unfinished or has no 'Do not:' line" % p)
    base = merge_base()
    if base and check_change(base, errors, warnings) and not ci and setting("Test command") and not run_tests():
        errors.append("the tests fail")
    for w in warnings:
        print("WARN  " + w)
    for e in errors:
        print("ERROR " + e)
    print("%d errors, %d warnings" % (len(errors), len(warnings)))
    sys.exit(1 if errors else 0)


def main(args):
    if args[:1] in (["-h"], ["--help"]):
        return print(__doc__)
    os.chdir(git("rev-parse", "--show-toplevel").strip())
    if args in ([], ["--ci"]):
        check(bool(args))
    elif args == ["index"]:
        write_indexes()
    elif args[0] == "find" and len(args) > 1:
        find(args[1:])
    elif args[0] == "new" and len(args) == 3:
        new(args[1], args[2])
    elif args[0] == "lock" and (len(args) == 2 or (len(args) == 4 and args[2] == "--reason" and args[3].strip())):
        lock(args[1], args[3] if len(args) == 4 else "")
    else:
        die(__doc__, 2)


if __name__ == "__main__":
    main(sys.argv[1:])
