#!/usr/bin/env python3
"""Prints everything a sub-agent needs for one job: brief.py CHANGE tests|code|review"""
import os
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent.parent.parent / "sdd" / "scripts"))
import check  # noqa: E402

COMMON = "Do this job yourself, without sub-agents. Leave the changes uncommitted. If something needed is missing or contradictory, stop and report it."

JOB = {
    "tests": """You write the tests; another agent writes the code afterwards.
- Give every criterion below at least one test that calls the project through its public interface and checks the result the criterion names.
- Change only test files (%(test_paths)s).
- Run them: each must fail because the behavior is missing, not because of a typo or the setup.""",
    "code": """You write the code that makes the existing tests pass.
- Change only the files under "Files".
- Run the tests as often as you like. They are frozen: a script compares them, so a test that looks wrong is something to stop and report.
- Follow the patterns of the code around your change. Fix the cause, for every input the requirement covers, not only the tested ones.""",
    "review": """You review code that another model wrote. Change no file.
Read `git diff %(base)s` and the code it touches, then look for:
1. a criterion the code does not meet, or a test that would still pass if the behavior broke;
2. bugs, security holes, lost data, callers that stop working;
3. in the changed files of specs/: text that is not true now, repeats another requirement, or contradicts one;
4. changes nobody asked for, and anything on the "Do not" list.""",
}

REPORT = {
    "tests": "For each criterion: its ID and `path::test_name`. Then the test output, and every assumption you made.",
    "code": "Files changed, the last test output, every assumption you made, and what you left undone.",
    "review": """First line: `pass` or `fail`. It is `fail` when a finding is a wrong result, an unmet criterion, a security or data risk, or an untrue spec.
Then every finding, the uncertain ones too: file:line, what goes wrong with which input, how sure you are, and whether it is a reason to fail.""",
}


def requirement_text(base, related):
    parts = []
    changed = check.changed_requirements(base)
    for i, old, new in changed:
        if new is None:
            parts.append("REMOVED, its behavior must go:\n" + old)
        else:
            parts.append(("NEW:\n" if old is None else "CHANGED, this is the new text:\n") + new)
    current = {}
    for p in check.documents("specs"):
        current.update(check.requirements(p.read_text()))
    for i in related:
        if i not in current:
            check.die("Related: %s is not in specs/." % i)
        if i not in [c[0] for c in changed]:
            parts.append("UNCHANGED, must still hold:\n" + current[i][1])
    capabilities = {i.rsplit("-", 1)[0][2:] for i in [c[0] for c in changed] + related}
    return "\n\n".join(parts), capabilities


def names(text, field):
    value = check.field(text, field)
    return [] if value in ("", "none") else [v.strip(" `") for v in value.split(",")]


def main(name, job):
    os.chdir(check.git("rev-parse", "--show-toplevel").strip())
    path, text = check.load_change(name)
    problem = check.approval_problem(text)
    if problem:
        check.die("%s %s." % (path, problem))
    base = check.merge_base()
    facts = {"base": base, "test_paths": ", ".join(check.setting("Test paths"))}
    requirements, capabilities = requirement_text(base, names(text, "Related"))
    limits = [check.section(text, "Do not")]
    for p in check.documents("docs/decisions"):
        decision = p.read_text()
        applies = names(decision, "Applies to")
        if "all" in applies or capabilities & set(applies):
            limits.append("- %s (%s)" % (check.field(decision, "Do not"), p))
    parts = [
        ("Your job", JOB[job] % facts + "\n\n" + COMMON),
        ("What the user asked for", check.section(text, "Request")),
        ("Requirements", requirements),
        ("Design", check.section(text, "Design")),
        ("Files", check.field(text, "Files") if job != "tests" else ""),
        ("Do not", "\n".join(x for x in limits if x)),
        ("Out of scope", check.section(text, "Out of scope")),
        ("Test command", "\n".join("`%s`" % c for c in check.setting("Test command"))),
        ("Report", REPORT[job]),
    ]
    print("# %s: %s\n" % (name, check.field(text, "Summary")))
    print("\n\n".join("## %s\n\n%s" % p for p in parts if p[1]))


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[2] not in JOB:
        check.die(__doc__, 2)
    main(sys.argv[1], sys.argv[2])
