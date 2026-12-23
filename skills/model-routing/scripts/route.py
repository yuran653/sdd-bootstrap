#!/usr/bin/env python3
"""Picks the model for a sub-agent from the work, the files and the quota left.

route.py tests|code|complex|review --change NAME   prints the delegate_task call, notes the run in the change file
route.py mechanical [FILE...]                      work without a change file
route.py result NAME pass|fail                     records the review's verdict for the code and the review
route.py quota                                     percentages left
Options: --skip MODEL (it did not start), --author claude|gemini|deepseek (review, when no run names the author),
--again (the user agreed to another round after two failures)
Exit 3 means: stop and ask the user.
"""
import argparse
import datetime
import json
import os
import re
import subprocess
import sys
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

SKILL = Path(__file__).resolve().parent.parent
sys.dont_write_bytecode = True
sys.path.insert(0, str(SKILL.parent / "sdd" / "scripts"))
import check  # noqa: E402

MIN_LEFT = 15  # percent; below this a running task could hit the limit
CACHE = Path.home() / ".cache" / "sdd" / "quota.json"
CACHE_SECONDS = 600
OPTION = {"claudeAgent": "effort", "antigravity": "thought_level", "opencode": "variant"}
ROLE = {"tests": "test", "code": "implementation", "review": "review", "mechanical": "general"}
LADDER = ["code-light", "code-full", "complex"]


# --- quota -------------------------------------------------------------------


def parse_claude(out):
    # shortcut: `claude -p /usage` has no JSON form, so its text is parsed; switch when it gets one
    used = [int(n) for n in re.findall(r"^Current (?:session|week)[^:]*: *(\d+)(?:\.\d+)?% used", out, re.M)]
    return {"claude": 100 - max(used)} if len(used) >= 2 else {}


def parse_agy(out):
    left = {}
    for group in json.loads(out[out.index("{"):])["command"]["data"]["groups"]:
        for bucket in group["buckets"]:
            pool = {"gemini": "gemini", "3p": "agy-claude"}.get(bucket["id"].split("-")[0])
            if pool:
                # an empty bucket may come without its number, so a missing one counts as 0
                left[pool] = min(left.get(pool, 100), int((bucket.get("remaining_fraction") or 0) * 100))
    return left


def read_usage(command, parse):
    """Tries three times: the first call after a pause renews a login and can lose its connection."""
    for _ in range(3):
        try:
            r = subprocess.run(command, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=20, cwd=tempfile.gettempdir())
            left = parse(r.stdout)
            if left:
                return left
        except (OSError, subprocess.TimeoutExpired, ValueError, KeyError, TypeError):
            pass
    return {}


def quota():
    """{pool: percent left}; a pool that could not be read is missing."""
    try:
        cached = json.loads(CACHE.read_text())
        if 0 <= time.time() - cached["time"] < CACHE_SECONDS:
            return cached["left"]
    except (OSError, ValueError, KeyError):
        pass
    with ThreadPoolExecutor() as pool:
        claude = pool.submit(read_usage, ["claude", "-p", "/usage"], parse_claude)
        agy = pool.submit(read_usage, ["agy", "usage", "--json"], parse_agy)
        left = {**claude.result(), **agy.result()}
    if len(left) == 3:
        CACHE.parent.mkdir(parents=True, exist_ok=True)
        CACHE.write_text(json.dumps({"time": time.time(), "left": left}))
    return left


def pool_of(provider, model):
    if provider == "opencode":
        return None  # paid per use, capped on the key itself
    if provider == "claudeAgent":
        return "claude"
    return "gemini" if model.startswith("gemini") else "agy-claude"


# --- choice ------------------------------------------------------------------


def family(model):
    return next((f for f in ("claude", "gemini", "deepseek") if f in model), model)


def short(model):
    return model.split("/")[-1]


def table():
    rows = {}
    for line in (SKILL / "models.tsv").read_text().splitlines():
        if line.strip() and not line.startswith("#"):
            work, provider, model, effort = line.split("\t")
            rows.setdefault(work, []).append((provider, model, effort))
    return rows


def is_sensitive(files):
    """True when a file, or anything inside a folder or glob, is on the Sensitive paths line."""
    sensitive = check.setting("Sensitive paths")
    inside = [f for f in check.git("ls-files", "--cached", "--others", "--exclude-standard").splitlines() if check.matches(f, files)]
    return any(check.matches(f, sensitive) for f in files + inside) or any(check.matches(s, files) for s in sensitive)


def stop(message):
    check.die("STOP, ask the user: " + message, 3)


def choose(work, size, sensitive, runs, author=None, skip=(), again=False):
    """Returns (row name, candidates in order) before quota is looked at."""
    rows = {k: [c for c in v if c[1] not in skip and short(c[1]) not in skip] for k, v in table().items()}
    coding = [r for r in runs if r[1] in LADDER + ["sensitive"]]
    if work == "review":
        author = author or (family(coding[-1][2]) if coding and coding[-1][3] != "fail" else None)
        if not author:
            check.die("No run since the last failure names who wrote the code: add --author claude|gemini|deepseek.")
        row = "review-light" if size == "light" and not sensitive else "review-full"
        return row, [c for c in rows[row] if family(c[1]) != author]
    failed = [r[2] for r in coding if r[3].startswith("fail")]
    if work in ("code", "complex"):
        if len(failed) >= 2 and not again:
            stop("the code failed review twice. Show both reviews; with their agreement, add --again.")
        step = LADDER.index("complex" if work == "complex" else "code-" + size)
        work = LADDER[min(step + len(failed), 2)]
    if sensitive and work != "tests":
        return "sensitive", rows["sensitive"]
    if work not in LADDER:
        return work, rows[work]
    return work, [c for c in rows[work] if short(c[1]) not in failed] or (rows[work] if again else [])


def pick(candidates, left):
    """The first candidate with quota, and why the ones before it were passed over."""
    notes = []
    for provider, model, effort in candidates:
        pool = pool_of(provider, model)
        if pool is None or left.get(pool, -1) >= MIN_LEFT:
            return (provider, model, effort), notes
        notes.append("%s: %s" % (model, "%d%% left" % left[pool] if pool in left else "quota could not be read"))
    return None, notes


def note_run(path, work, model):
    """Adds a pending row, replacing one for the same job that never started."""
    same = LADDER + ["sensitive"] if work in LADDER + ["sensitive"] else [work]
    lines = [(line, check.RUN.match(line.strip())) for line in path.read_text().splitlines(True)]
    text = "".join(line for line, m in lines if not (m and m.group(2) in same and m.group(4) == "pending"))
    if not text.rstrip().endswith("|"):
        check.die("%s must end with its Runs table." % path)
    path.write_text(text.rstrip("\n") + "\n| %s | %s | %s | pending |\n" % (datetime.date.today(), work, model))


def route(a):
    path, text, files = None, "", a.files
    if a.change:
        path, text = check.load_change(a.change)
        problem = check.approval_problem(text)
        if problem:
            check.die("%s %s." % (path, problem))
        files = files + check.quoted(check.field(text, "Files"))
    elif a.work != "mechanical":
        check.die("%s needs --change NAME." % a.work)
    sensitive = is_sensitive(files)
    row, candidates = choose(a.work, check.field(text, "Size"), sensitive, check.runs(text), a.author, a.skip, a.again)
    found, notes = pick(candidates, quota() if any(pool_of(p, m) for p, m, _ in candidates) else {})
    for n in notes:
        print("passed over " + n)
    if not found:
        stop("no model is available for %s." % row)
    provider, model, effort = found
    call = {"target": {"providerInstanceId": provider, "model": model, "options": {OPTION[provider]: effort}}}
    role = "code" if a.work == "complex" else a.work
    call["role"] = ROLE[role]
    if a.change and a.work != "mechanical":
        note_run(path, "review" if role == "review" else row if role == "code" else "tests", short(model))
        call["title"] = "%s: %s" % (a.change, role)
        call["task"] = (
            "Run `python3 .agents/skills/model-routing/scripts/brief.py %s %s` in the project root. It prints your "
            "complete instructions; follow them. If it fails, report its output and stop." % (a.change, role)
        )
    else:
        call["task"] = "WRITE HERE: goal, files, limits, the command that proves it is done, what to report"
    print("%s -> %s, %s" % (row, model, effort))
    print(json.dumps(call, indent=2))


def result(name, verdict):
    path, text = check.load_change(name)
    if verdict == "pass" and [r[1::2] for r in check.runs(text)][-1:] != [("review", "pending")]:
        check.die("Code passes only through its review: route.py review --change %s." % name)
    text, n = check.settle(text, verdict)
    if not n:
        check.die("%s has no pending run." % path)
    path.write_text(text)
    print("%d runs: %s" % (n, verdict))


def main(argv):
    if argv[:1] == ["quota"]:
        left = quota()
        for pool in ("claude", "gemini", "agy-claude"):
            print("%s: %s" % (pool, "%d%% left" % left[pool] if pool in left else "could not be read"))
        return
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("work", choices=["tests", "code", "complex", "review", "mechanical", "result"])
    p.add_argument("files", nargs="*")
    p.add_argument("--change")
    p.add_argument("--author", choices=["claude", "gemini", "deepseek"])
    p.add_argument("--skip", action="append", default=[])
    p.add_argument("--again", action="store_true")
    a = p.parse_args(argv)
    top = check.git("rev-parse", "--show-toplevel").strip()
    if a.work != "result":
        a.files = [os.path.relpath(os.path.realpath(f), os.path.realpath(top)) for f in a.files]
    os.chdir(top)
    if a.work == "result":
        if len(a.files) != 2 or a.files[1] not in ("pass", "fail"):
            p.error("result needs NAME and pass or fail")
        result(*a.files)
    else:
        route(a)


if __name__ == "__main__":
    main(sys.argv[1:])
