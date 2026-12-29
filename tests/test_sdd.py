"""Runs the real scripts in a throwaway project, with a stand-in for the agy command."""
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CHECK = ".agents/skills/sdd/scripts/check.py"
ROUTE = ".agents/skills/model-routing/scripts/route.py"
BRIEF = ".agents/skills/model-routing/scripts/brief.py"
SPEC = """# export

## Purpose

Lets a user download their data.

## Requirements

### R-export-01: CSV export

The export uses commas.

- **R-export-01.a** [verified] WHEN a user exports THEN values are separated by commas.
  Test: tests/test_export.py::test_commas
"""


class Sdd(unittest.TestCase):
    ready = None  # an installed sample project, built by the first test and copied by the others

    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp()).resolve()
        self.addCleanup(shutil.rmtree, self.tmp)
        self.dir = self.tmp / "project"
        (self.tmp / "bin").mkdir()
        self.env = {
            "PATH": "%s:%s" % (self.tmp / "bin", os.environ["PATH"]),
            "HOME": str(self.tmp),
            **{"GIT_%s_%s" % (a, b): "t@example.com" for a in ("AUTHOR", "COMMITTER") for b in ("NAME", "EMAIL")},
        }
        self.quota()
        if not Sdd.ready:
            self.dir.mkdir()
            self.build()
            Sdd.ready = Path(tempfile.mkdtemp()) / "project"
            shutil.copytree(self.dir, Sdd.ready, symlinks=True)
            unittest.addModuleCleanup(shutil.rmtree, Sdd.ready.parent)
        else:
            shutil.copytree(Sdd.ready, self.dir, symlinks=True)

    def build(self):
        self.sh("git init -q -b main . && sh %s/install.sh ." % ROOT)
        agents = self.read("AGENTS.md")
        for name, value in {"Test command": "`python3 -B -m unittest discover -q tests`", "Test paths": "`tests/`", "Sensitive paths": "`src/auth/`"}.items():
            agents = re.sub(r"(?m)^- %s:.*$" % name, "- %s: %s" % (name, value), agents)
        self.write("AGENTS.md", re.sub(r"(?m)^.*TODO:.*\n", "", agents))
        self.write("src/export.py", "SEP = ','\n")
        self.write("tests/test_export.py", self.unit_test("test_commas", ","))
        self.write("specs/export.md", SPEC)
        self.py(CHECK, "index")
        self.commit("start")

    # helpers

    def sh(self, command, code=0):
        r = subprocess.run(command, shell=True, cwd=self.dir, env=self.env, capture_output=True, text=True)
        self.assertEqual(r.returncode, code, "%s\n%s%s" % (command, r.stdout, r.stderr))
        return r.stdout + r.stderr

    def py(self, script, *args, code=0):
        r = subprocess.run([sys.executable, script, *args], cwd=self.dir, env=self.env, capture_output=True, text=True)
        self.assertEqual(r.returncode, code, "%s %s\n%s%s" % (script, args, r.stdout, r.stderr))
        return r.stdout + r.stderr

    def read(self, path):
        return (self.dir / path).read_text()

    def write(self, path, text):
        (self.dir / path).parent.mkdir(parents=True, exist_ok=True)
        (self.dir / path).write_text(text)

    def edit(self, path, old, new):
        self.assertIn(old, self.read(path))
        self.write(path, self.read(path).replace(old, new))

    def commit(self, message, name=None):
        self.sh("git add -A && git commit -q -m '%s'%s" % (message, " -m 'Change: %s'" % name if name else ""))

    def unit_test(self, name, sep):
        return (
            "import sys, unittest\nsys.path.insert(0, 'src')\nimport export\n\n\nclass T(unittest.TestCase):\n"
            "    def %s(self):\n        self.assertEqual(export.SEP, '%s')\n" % (name, sep)
        )

    def quota(self, gemini=0.9, third=0.9, agy_failures=0):
        """Stand-in for agy usage; fails the given number of times first."""
        groups = [{"buckets": [{"id": p + "-weekly", "remaining_fraction": v}, {"id": p + "-5h", "remaining_fraction": 1}]} for p, v in (("gemini", gemini), ("3p", third))]
        (self.tmp / "usage.json").write_text(json.dumps({"command": {"data": {"groups": groups}}}))
        (self.tmp / "calls").write_text("")
        path = self.tmp / "bin" / "agy"
        path.write_text("#!/bin/sh\necho x >> {0}/calls; [ $(grep -c x {0}/calls) -gt {1} ] && cat {0}/usage.json\n".format(self.tmp, agy_failures))
        path.chmod(0o755)
        shutil.rmtree(self.tmp / ".cache", ignore_errors=True)

    def start_change(self, size="light", files="`src/export.py`", approved="2026-12-23"):
        """A change that turns commas into semicolons, up to the approved spec."""
        self.sh("git switch -q -c change/semicolon")
        self.py(CHECK, "new", "change", "semicolon")
        text = self.read("changes/semicolon.md")
        for name, value in {"Summary": "Exports use semicolons", "Size": size, "Files": files, "Approved": approved}.items():
            text = re.sub(r"(?m)^%s:.*$" % name, "%s: %s" % (name, value), text)
        text = re.sub(r"(?m)^TODO: what the user.*$", "Excel here needs semicolons.", text)
        text = re.sub(r"(?m)^- TODO: R-name-01.*$", "- R-export-01: commas → semicolons, because of Excel", text)
        self.write("changes/semicolon.md", text)
        self.edit("specs/export.md", "uses commas", "uses semicolons")
        self.edit("specs/export.md", "[verified] WHEN a user exports THEN values are separated by commas", "[planned] WHEN a user exports THEN values are separated by semicolons")
        self.commit("spec", "semicolon")

    def write_tests(self):
        self.write("tests/test_export.py", self.unit_test("test_semicolons", ";"))

    def finish_change(self):
        self.write_tests()
        self.py(CHECK, "lock", "semicolon")
        self.commit("tests", "semicolon")
        self.py(ROUTE, "code", "--change", "semicolon")
        self.write("src/export.py", "SEP = ';'\n")
        self.commit("code", "semicolon")
        self.py(ROUTE, "review", "--change", "semicolon")
        self.py(ROUTE, "result", "semicolon", "pass")
        self.edit("specs/export.md", "[planned]", "[verified]")
        self.edit("specs/export.md", "test_commas", "test_semicolons")
        self.py(CHECK, "index")
        self.commit("done", "semicolon")

    def route(self, *args, code=0):
        out = self.py(ROUTE, *args, code=code)
        return json.loads(out[out.index("{"):])["target"]["model"].split("/")[-1] if code == 0 else out

    # install.sh

    def test_install_gives_every_tool_the_rules_and_leaves_your_files_alone(self):
        self.assertEqual(self.read("CLAUDE.md"), "@AGENTS.md\n")
        self.assertEqual(self.read("GEMINI.md"), "@AGENTS.md\n")
        self.assertIn("name: sdd", self.read(".claude/skills/sdd/SKILL.md"))
        self.write("CLAUDE.md", "my own rule\n")
        self.commit("own rule")
        out = self.sh("sh %s/install.sh --ci ." % ROOT)
        self.assertIn("CLAUDE.md has its own text", out)
        self.assertEqual(self.sh("git status --porcelain").split(), ["??", ".github/"])

    def test_install_refuses_the_old_version_and_unsaved_skill_edits(self):
        self.write(".agents/skills/sdd/SKILL.md", "edited")
        self.assertIn("uncommitted", self.sh("sh %s/install.sh ." % ROOT, code=1))
        self.write(".agents/skills/sdd-change/SKILL.md", "old")
        self.assertIn("old SDD", self.sh("sh %s/install.sh ." % ROOT, code=1))

    # check.py

    def test_a_whole_change_passes(self):
        self.start_change()
        self.edit("changes/semicolon.md", "## Design\n", "## Design\n\n| new | pending |\n")
        self.write("changes/shot.png", "")
        (self.dir / "changes/shot.png").write_bytes(b"\x89PNG")
        self.finish_change()
        self.assertIn("| new | pending |", self.read("changes/semicolon.md"))
        self.assertIn("0 errors, 0 warnings", self.py(CHECK))
        self.assertIn("0 errors, 0 warnings", self.py(CHECK, "--ci"))
        self.sh("git switch -q main && git merge -q --no-ff -m merge change/semicolon")
        self.assertIn("0 errors, 0 warnings", self.py(CHECK, "--ci"))

    def test_verified_needs_a_real_test(self):
        self.edit("specs/export.md", "test_commas", "test_nothing")
        self.assertIn("does not exist", self.py(CHECK, code=1))

    def test_spec_format_is_enforced(self):
        self.edit("specs/export.md", "[verified]", "[done]")
        self.assertIn("does not follow the spec template", self.py(CHECK, code=1))
        self.write("specs/export.md", SPEC + "\n" + SPEC[SPEC.index("### ") :] + "\nTODO: more\n")
        out = self.py(CHECK, code=1)
        self.assertIn("R-export-01 is also in", out)
        self.assertIn("still has a TODO:", out)
        self.write("specs/export.md", SPEC.replace("R-export-01", "R-export-tax-01"))
        self.assertIn("must be named R-export-NN", self.py(CHECK, code=1))

    def test_a_criterion_cannot_borrow_the_test_of_the_next_one(self):
        self.edit("specs/export.md", "- **R-export-01.a**", "- **R-export-01.b** [verified] WHEN nothing THEN nothing.\n- **R-export-01.a**")
        self.commit("no test")
        self.assertIn("R-export-01.b is verified, but its test '' does not exist", self.py(CHECK, code=1))

    def test_criteria_may_wrap_and_test_names_may_hold_commas(self):
        self.write("tests/a.test.ts", "test('[csv] uses commas, not tabs')")
        self.edit("specs/export.md", "THEN values", "THEN\n  values")
        self.edit("specs/export.md", "Test: tests", "Test: `tests/a.test.ts::[csv] uses commas, not tabs`, tests")
        self.write("specs/mockup.png", "")
        (self.dir / "specs/mockup.png").write_bytes(b"\x89PNG")
        self.commit("other tests")
        self.assertIn("0 errors", self.py(CHECK))

    def test_every_test_command_counts_and_setup_must_be_finished(self):
        self.edit("AGENTS.md", "-q tests`", "-q tests`, `false`")
        self.write("src/export.py", "SEP = ','  # same\n")
        self.assertIn("the tests fail", self.py(CHECK, code=1))
        self.edit("AGENTS.md", "- Sensitive paths: `src/auth/`", "- Sensitive paths: TODO: files")
        self.assertIn("Sensitive paths", self.py(CHECK, code=1))

    def test_planned_unapproved_and_unreviewed_work_cannot_merge(self):
        self.start_change(approved="no")
        self.write("src/export.py", "SEP = ';'\n")
        out = self.py(CHECK, code=1)
        for problem in ("is still planned", "is not approved", "must be a review that passed"):
            self.assertIn(problem, out)

    def test_spec_edit_needs_a_change_that_names_it(self):
        self.edit("specs/export.md", "uses commas", "uses tabs")
        self.assertIn("without a file in changes/", self.py(CHECK, code=1))
        self.edit("specs/export.md", "uses tabs", "uses commas")
        self.start_change()
        self.edit("changes/semicolon.md", "R-export-01", "the export")
        self.assertIn("does not mention R-export-01", self.py(CHECK, code=1))

    def test_lock_needs_tests_that_fail_before_the_code(self):
        self.start_change()
        self.assertIn("No test file changed", self.py(CHECK, "lock", "semicolon", code=1))
        self.write("tests/test_export.py", self.unit_test("test_semicolons", ","))
        self.assertIn("pass without the code", self.py(CHECK, "lock", "semicolon", code=1))
        self.write_tests()
        self.write("src/export.py", "SEP = ';'\n")
        self.assertIn("prove nothing", self.py(CHECK, "lock", "semicolon", code=1))

    def test_lock_refuses_test_runs_that_leave_files(self):
        self.edit("AGENTS.md", "-q tests`", "-q tests; echo x >> tests/report; false`")
        self.commit("messy tests")
        self.start_change()
        self.write_tests()
        self.assertIn(".gitignore: tests/report", self.py(CHECK, "lock", "semicolon", code=1))
        self.assertIn(".gitignore: tests/report", self.py(CHECK, "lock", "semicolon", code=1))

    def test_editing_a_locked_test_is_caught(self):
        self.start_change()
        self.finish_change()
        self.write("tests/test_export.py", self.unit_test("test_semicolons", ";") + "# weaker\n")
        self.assertIn("not the locked ones", self.py(CHECK, code=1))
        self.py(CHECK, "lock", "semicolon", "--reason", "typo in the test")
        self.assertIn("0 errors", self.py(CHECK))
        self.sh("git checkout -q main -- tests")
        self.assertIn("not the locked ones", self.py(CHECK, code=1))

    def test_code_after_the_review_needs_another_review(self):
        self.start_change()
        self.finish_change()
        self.route("code", "--change", "semicolon")
        self.assertIn("only through its review", self.py(ROUTE, "result", "semicolon", "pass", code=1))
        self.edit("changes/semicolon.md", "| pending |", "|  pass  |")
        self.assertIn("must be a review that passed", self.py(CHECK, code=1))

    def test_warnings_for_growth_strangers_and_missing_trailers(self):
        self.start_change()
        self.finish_change()
        self.sh("git switch -q main && git merge -q --no-ff -m merge change/semicolon && git switch -q -c change/more")
        self.write("specs/export.md", self.read("specs/export.md") + "\nMore text.\n")
        self.write("src/other.py", "")
        self.write("changes/more.md", self.read("changes/semicolon.md").replace("Files: `src/export.py`", "Files: `src/new.py`").replace("Tests: locked", "Tests: was locked"))
        self.commit("no trailer")
        out = self.py(CHECK)
        for warning in ("only grew", "changed outside 'Files'", "commits without 'Change: more'"):
            self.assertIn(warning, out)

    def test_find_searches_specs_changes_and_decisions(self):
        self.start_change()
        path = self.py(CHECK, "new", "decision", "Tabs as separator").strip()
        self.assertEqual(path, "docs/decisions/001-tabs-as-separator.md")
        self.assertIn("git show %s:" % self.sh("git rev-parse main")[:10], self.read(path))
        self.write(path, "# 001\n\nDo not: use tabs, Excel ignores them\nApplies to: export\n")
        out = self.py(CHECK, "find", "excel")
        self.assertIn("Do not: use tabs", out)
        self.assertIn("Summary: Exports use semicolons", out)
        self.assertIn("The export uses semicolons.", self.py(CHECK, "find", "r-export-01", "semicolons"))
        self.py(CHECK, "index")
        self.assertIn("use tabs", self.read("docs/decisions/INDEX.md"))
        self.assertIn("R-export-01 CSV export", self.read("specs/INDEX.md"))

    # route.py

    def test_each_kind_of_work_gets_its_model(self):
        self.start_change()
        self.assertEqual(self.route("tests", "--change", "semicolon"), "claude-sonnet-5-5")
        self.assertEqual(self.route("code", "--change", "semicolon"), "deepseek-v4.1-flash-1214")
        self.assertEqual(self.route("review", "--change", "semicolon"), "gemini-helium")
        self.assertEqual(self.route("complex", "--change", "semicolon"), "gemini-4-neon")
        self.assertEqual(self.route("mechanical", "README.md"), "deepseek-v4.1-flash-1214")
        self.edit("changes/semicolon.md", "Size: light", "Size: full")
        self.assertEqual(self.route("code", "--change", "semicolon"), "gemini-helium")
        self.assertEqual(self.route("review", "--change", "semicolon"), "claude-sonnet-5-5")

    def test_sensitive_files_always_get_the_strongest_model(self):
        self.assertEqual(self.route("mechanical", "src/auth/login.py"), "gemini-4-neon")
        self.assertEqual(self.route("mechanical", "src/"), "gemini-4-neon")
        self.assertEqual(self.route("mechanical", "./src/x/../auth/login.py"), "gemini-4-neon")
        self.assertEqual(self.route("mechanical", str(self.dir / "src/auth/login.py")), "gemini-4-neon")
        self.assertIn("gemini-4-neon", self.sh("cd src && python3 ../%s mechanical auth/login.py" % ROUTE))
        self.write("src/auth/index.ts", "")
        self.commit("same name in another folder")
        self.assertEqual(self.route("mechanical", "index.ts"), "deepseek-v4.1-flash-1214")
        self.edit("AGENTS.md", "`src/auth/`", "`src/auth/`, `app/[id]/`, `*.sql`")
        self.assertEqual(self.route("mechanical", "app/[id]/page.tsx"), "gemini-4-neon")
        self.assertEqual(self.route("mechanical", "db/1.sql"), "gemini-4-neon")
        self.edit("AGENTS.md", "`*.sql`", "`**/*.key`")
        self.assertEqual(self.route("mechanical", "a.key"), "gemini-4-neon")
        self.edit("AGENTS.md", "`**/*.key`", "src/pay/")
        self.assertIn("nothing outside the backticks", self.route("mechanical", "src/pay/card.py", code=1))
        self.edit("AGENTS.md", ", src/pay/", "")
        self.commit("more sensitive paths")
        self.start_change(files="`src/*`")
        self.assertEqual(self.route("code", "--change", "semicolon"), "gemini-4-neon")
        self.assertEqual(self.route("review", "--change", "semicolon"), "claude-sonnet-5-5")
        self.quota(gemini=0.05)
        self.assertIn("STOP", self.route("code", "--change", "semicolon", code=3))
        for files in ("src/auth/login.py", "`src/export.py`, src/auth/login.py", "`src/auth/login.py"):
            self.write("changes/semicolon.md", re.sub(r"(?m)^Files:.*$", "Files: " + files, self.read("changes/semicolon.md")))
            self.assertIn("in backticks", self.route("code", "--change", "semicolon", code=1))

    def test_low_or_unreadable_quota_moves_to_the_next_model(self):
        self.start_change()
        self.quota(third=0.05)
        self.assertEqual(self.route("tests", "--change", "semicolon"), "deepseek-v4.1-flash-1214")
        self.quota(agy_failures=9)
        self.assertEqual(self.route("tests", "--change", "semicolon"), "deepseek-v4.1-flash-1214")
        self.assertIn("STOP", self.route("tests", "--change", "semicolon", "--skip", "deepseek-v4.1-flash-1214", code=3))
        self.edit("changes/semicolon.md", "Size: light", "Size: full")
        self.assertIn("STOP", self.route("code", "--change", "semicolon", code=3))

    def test_quota_survives_a_lost_connection_and_is_remembered(self):
        self.quota(agy_failures=2)
        self.assertIn("gemini: 90% left", self.py(ROUTE, "quota"))
        self.py(ROUTE, "quota")
        self.assertEqual((self.tmp / "calls").read_text().count("x"), 3)
        self.quota()
        (self.tmp / "usage.json").write_text((self.tmp / "usage.json").read_text().replace("0.9", "null", 1))
        self.assertIn("gemini: 0% left\nagy-claude: 90% left", self.py(ROUTE, "quota"))

    def test_failed_code_moves_up_then_stops(self):
        self.start_change()
        self.route("tests", "--change", "semicolon")
        self.write_tests()
        self.py(CHECK, "lock", "semicolon")
        for model in ("deepseek-v4.1-flash-1214", "gemini-helium"):
            self.assertEqual(self.route("code", "--change", "semicolon"), model)
            self.py(ROUTE, "result", "semicolon", "fail")
            self.assertIn("| tests | claude-sonnet-5-5 | pass |", self.read("changes/semicolon.md"))
            if model.startswith("deepseek"):
                self.assertEqual(self.route("code", "--change", "semicolon", "--skip", "gemini-helium"), "gemini-4-neon")
        self.assertIn("STOP", self.route("code", "--change", "semicolon", code=3))
        self.assertIn("--author", self.route("review", "--change", "semicolon", code=1))
        for model in ("gemini-4-neon", "gemini-4-neon"):
            self.assertEqual(self.route("code", "--change", "semicolon", "--again"), model)
            self.py(ROUTE, "result", "semicolon", "fail")
        self.quota(third=0.05)
        self.assertEqual(self.route("tests", "--change", "semicolon"), "deepseek-v4.1-flash-1214")

    def test_skip_replaces_the_run_that_never_started(self):
        self.start_change()
        self.route("code", "--change", "semicolon")
        self.assertEqual(self.route("code", "--change", "semicolon", "--skip", "deepseek-v4.1-flash-1214"), "gemini-helium")
        self.assertEqual(self.route("complex", "--change", "semicolon"), "gemini-4-neon")
        self.assertEqual(self.read("changes/semicolon.md").count("pending"), 1)

    # brief.py

    def test_brief_holds_what_the_job_needs_and_nothing_unapproved(self):
        self.start_change()
        self.write("docs/decisions/001-tabs.md", "Do not: use tabs\nApplies to: export\n")
        self.write("docs/decisions/002-mail.md", "Do not: send mail\nApplies to: mail\n")
        out = self.py(BRIEF, "semicolon", "code")
        for part in ("Excel here needs semicolons.", "separated by semicolons", "`src/export.py`", "use tabs", "unittest discover"):
            self.assertIn(part, out)
        self.assertNotIn("send mail", out)
        self.assertIn("git diff " + self.sh("git rev-parse main").strip(), self.py(BRIEF, "semicolon", "review"))
        self.edit("changes/semicolon.md", "Approved: 2026-12-23", "Approved: no")
        self.assertIn("not approved", self.py(BRIEF, "semicolon", "code", code=1))
        self.assertIn("not approved", self.route("code", "--change", "semicolon", code=1))

    def test_archived_changes_do_not_count_as_active_on_migration_branch(self):
        self.start_change()
        self.finish_change()
        self.write("changes/old-one.md", "# old-one\n\nSummary: Old change\nDate: 2026-12-01\nStatus: archived\n")
        self.write("changes/old-two.md", "# old-two\n\nSummary: Another old change\nDate: 2026-12-02\nStatus: archived\n")
        self.py(CHECK, "index")
        self.assertIn("0 errors", self.py(CHECK, "--ci"))
        (self.dir / "changes/semicolon.md").unlink()
        self.py(CHECK, "index")
        self.assertIn("without a file in changes/", self.py(CHECK, "--ci", code=1))


if __name__ == "__main__":
    unittest.main()
