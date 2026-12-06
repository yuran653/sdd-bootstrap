---
name: sdd-bootstrap
description: Bootstraps a spec-driven repository structure for coding agents in a new or existing project - AGENTS.md entry file, constitution, architecture doc, capability specs, change folders, decision log, SDD integrity check, CI (GitHub or GitLab), and the change-cycle skill. Use when asked to bootstrap, initialise or set up SDD or an agent-ready structure in a repository. Stack-agnostic - creates documents, folders, and SDD checks only, no source code or toolchain.
metadata:
  version: "0.8.0"
---

# sdd-bootstrap

Creates the structure below in a target repository, then fills in the project-specific values. Templates are copied, not rewritten: do not rephrase them.

```
AGENTS.md                         entry file, always loaded - keep it thin
CLAUDE.md, GEMINI.md              one-line redirects to AGENTS.md
docs/architecture.md              modules and allowed dependencies
docs/constitution.md              non-negotiable rules and what enforces each
docs/decisions/INDEX.md           decision log and the binding "Do not" list
specs/INDEX.md                    registry of capability specs (current behavior)
changes/archive/                  finished changes
scripts/sdd-check.sh              automated SDD integrity check
scripts/protect-branch.sh         one-time GitHub branch protection for C-02
.github/workflows/sdd-check.yml   CI (--ci github, default) or .gitlab-ci.yml (--ci gitlab)
.agents/skills/sdd-change/        the change cycle and its templates, loaded on demand
.agents/skills/model-routing/     sub-agent model routing (C-07), mandatory, read at session start
```

## Inputs

Take these from the user's prompt:

| Input | `--set` key |
|---|---|
| Project name | `PROJECT_NAME` |
| Purpose, one or two sentences | `PROJECT_PURPOSE` |
| Stack | `STACK` |
| Build command | `CMD_BUILD` |
| Lint command | `CMD_LINT` |
| Type-check command | `CMD_TYPECHECK` |
| Test command | `CMD_TEST` |
| Single-test command with `{path}` and `{name}`, e.g. `pytest {path}::{name}` (optional; enables the red-green check) | `CMD_TEST_ONE` |
| CI: `github` (default), `gitlab` or `none` | `--ci` |
| GitLab only: Docker image with the project toolchain | `CI_IMAGE` |
| Initial modules, their paths and allowed dependencies (optional) | rows in `docs/architecture.md` |

If an input is missing, ask for all missing inputs in one message. If nobody can answer, pass `[TODO-CLARIFY: <question>]` as its value. Never invent a value, and never derive a command from what is usual for the stack. A command the project does not have is passed empty (`--set CMD_TYPECHECK=`): its lines are deleted, never faked.

## Steps

1. **Check the target.** The target is the repository root. If `AGENTS.md`, `specs/` or `changes/` already exist there, run `bootstrap.sh --dry-run` first, report what would be created, appended and skipped, and ask before proceeding (see "Existing repository (brownfield)").
2. **Copy and fill.** Run, with one `--set` per input:
   `sh <this-skill-dir>/scripts/bootstrap.sh --ci <ci> --set PROJECT_NAME='...' --set CMD_TEST='...' ... <target>`
   It copies `assets/project/` and the chosen `assets/ci/<ci>/` tree, marks `scripts/*.sh` executable, skips existing files, and fills placeholders only in files it created.
3. **Modules.** If modules were given, replace the `[TODO-CLARIFY]` row in `docs/architecture.md`: backticked paths, dependencies as module names or `-`.
4. **Record the stack decision** if a stack was given: create `docs/decisions/ADR-0001-stack.md` from `.agents/skills/sdd-change/assets/adr.md` and add its row to `docs/decisions/INDEX.md`. Write rejected alternatives only if the user named them; otherwise put `[TODO-CLARIFY: alternatives considered]`.
5. **Verify.** Run `sh <this-skill-dir>/scripts/check.sh <target>`. It must report zero unfilled `{{...}}` placeholders, find every `AGENTS.md` command in the CI file, and pass `scripts/sdd-check.sh`. It lists every `[TODO-CLARIFY]` and scans the git history for secrets.
6. **Report:** files created, appended and skipped; every open `[TODO-CLARIFY]`; secret-scan findings (fingerprints only, never values); and the step below that needs a human.

## Existing repository (brownfield)

`bootstrap.sh` never overwrites existing files. It appends to three, once each: the `<!-- sdd:begin -->`…`<!-- sdd:end -->` block to an existing `AGENTS.md`, and an `@AGENTS.md` line to an existing `CLAUDE.md` or `GEMINI.md` that does not mention `AGENTS.md`.

1. Run `bootstrap.sh --dry-run` with the same options and review the output.
2. Run it for real to add only the missing files.
3. If `AGENTS.md` already existed, add `sh scripts/sdd-check.sh` to its command list, and remove its own rules that the appended block now duplicates.
4. **Map, do not bulk-specify.** Add one row to `specs/INDEX.md` per capability the user can name, with its Code paths and Spec `not yet written`. Each spec is written through the spec-gap path the first time that capability changes. Ask for the capability list if the code does not make it obvious.
5. If an existing CI already runs the project's commands, the new CI file may drop its project-checks step; keep the SDD and secret-scan steps.
6. If `check.sh` reports secrets in the history, tell the user now: the CI secret scan fails until each is rotated and its fingerprint is listed in `.gitleaksignore`. Do not add fingerprints yourself; that is the user's decision.

**Other CI systems:** port the GitLab file's three jobs: `sh scripts/sdd-check.sh --strict --diff origin/<target branch>` on merge requests with full history, `sh scripts/sdd-check.sh` on the main branch, and the gitleaks history scan. Then update "Enforced by" in `docs/constitution.md`.

## Boundaries

- Do not create source code, linter, test or stack-specific CI configuration beyond the template's project-checks step.
- Do not add content to `AGENTS.md` beyond the template and the inputs. It is loaded on every task.
- Do not commit or push unless the user asked. Do not run `scripts/protect-branch.sh`: it changes repository settings, so a human with admin rights runs it.

## What remains after bootstrap

Enforced immediately: `C-01` (gitleaks history scan), `C-03` (criterion status and spec-to-test links; red-green when `CMD_TEST_ONE` is set), `C-04` (module-path heuristic), `C-05` (decision record keeping), `C-06` (test-weakening guard on pull requests) and `C-07` (model-routing file structure and pool isolation; delegation itself is discipline).

Needs a human: `C-02`. On GitHub, an admin runs `sh scripts/protect-branch.sh` (pull request, one approving review, passing `sdd-integrity`); it marks C-02 enforced. On GitLab, protect the branch and require passing pipelines and one approval in the project settings. Required review is also what makes "pre-authorized" Light changes and `sdd:light` commits accountable.

Stack-specific, outside this skill: formatter, linter, type-checker, test runner, and a dependency-boundary tool (`import-linter`, `dependency-cruiser`, `ArchUnit`) for the relative imports the C-04 heuristic cannot see. As each lands, update "Enforced by" in the constitution.
