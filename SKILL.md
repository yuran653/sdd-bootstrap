---
name: sdd-bootstrap
description: Bootstraps a spec-driven repository structure for coding agents in a new or existing project - AGENTS.md entry file, constitution, architecture doc, capability specs, change folders, decision log, SDD integrity check, and the change-cycle skill. Use when asked to bootstrap, initialise or set up SDD or an agent-ready structure in a repository. Stack-agnostic - creates documents, folders, and SDD checks only, no source code or toolchain.
metadata:
  version: "0.6.0"
---

# sdd-bootstrap

Creates the structure below in a target repository, then fills in the project-specific values. Templates are copied, not rewritten: do not rephrase them.

```
AGENTS.md                         entry file, always loaded - keep it thin
CLAUDE.md                         one-line redirect to AGENTS.md
docs/architecture.md              modules and allowed dependencies
docs/constitution.md              non-negotiable rules and what enforces each
docs/decisions/INDEX.md           decision log and the binding "Do not" list
specs/INDEX.md                    registry of capability specs (current behavior)
changes/archive/                  finished changes
scripts/sdd-check.sh              automated SDD integrity check
.github/workflows/sdd-check.yml   CI workflow for SDD checks and C-06 guard
.agents/skills/sdd-change/        the change cycle and its templates, loaded on demand
```

## Inputs

Take these from the user's prompt:

| Input | Placeholder |
|---|---|
| Project name | `{{PROJECT_NAME}}` |
| Purpose, one or two sentences | `{{PROJECT_PURPOSE}}` |
| Stack | `{{STACK}}` |
| Build command | `{{CMD_BUILD}}` |
| Lint command | `{{CMD_LINT}}` |
| Type-check command | `{{CMD_TYPECHECK}}` |
| Test command | `{{CMD_TEST}}` |
| Initial modules and their allowed dependencies (optional) | rows in `docs/architecture.md` |

If an input is missing, ask for all missing inputs in one message. If nobody can answer, write `[TODO-CLARIFY: <question>]` in its place. Never invent a value, and never derive a command from what is usual for the stack.

## Steps

1. **Check the target.** The target is the repository root. If `AGENTS.md`, `specs/` or `changes/` already exist there, run `sh <this-skill-dir>/scripts/bootstrap.sh --dry-run <target>` first, report what would be created vs. skipped, and ask before proceeding (see "Existing repository (brownfield)" below).
2. **Copy the templates.** Run `sh <this-skill-dir>/scripts/bootstrap.sh <target>`. It copies `assets/project/` into the target, preserving paths, marking `scripts/*.sh` executable, and skipping any file that already exists (except the `AGENTS.md`/`CLAUDE.md` appends described under brownfield). Without a shell, copy the tree by hand under the same rules.
3. **Fill the placeholders** in `AGENTS.md`, `docs/architecture.md`, `docs/constitution.md`, and `.github/workflows/sdd-check.yml`.
   - A command that does not exist for this project (for example, no type-check step): delete its line in both `AGENTS.md` and `.github/workflows/sdd-check.yml`. Do not fake one. If no commands exist at all, delete the `Build, lint, type-check, and test` step from `.github/workflows/sdd-check.yml`.
   - No modules given: leave the `[TODO-CLARIFY]` row in `docs/architecture.md`.
4. **Record the stack decision** if a stack was given: create `docs/decisions/ADR-0001-stack.md` from `.agents/skills/sdd-change/assets/adr.md` and add its row to `docs/decisions/INDEX.md`. Write rejected alternatives only if the user named them; otherwise put `[TODO-CLARIFY: alternatives considered]`.
5. **Verify.** Run `sh <this-skill-dir>/scripts/check.sh <target>`. It must report zero unfilled `{{...}}` placeholders, find every `AGENTS.md` command in the CI workflow, and pass `scripts/sdd-check.sh`. It also lists every `[TODO-CLARIFY]`.
6. **Report:** files created, files skipped, every open `[TODO-CLARIFY]`, and the remaining step below.

## Existing repository (brownfield)

`bootstrap.sh` never overwrites existing files, so it can safely add SDD scaffolding to an existing repository. It appends to two files, once each: the `<!-- sdd:begin -->`…`<!-- sdd:end -->` block to an existing `AGENTS.md`, and an `@AGENTS.md` line to an existing `CLAUDE.md` that does not mention `AGENTS.md`.

1. Run `sh <this-skill-dir>/scripts/bootstrap.sh --dry-run <target>` and review the output.
2. Run `sh <this-skill-dir>/scripts/bootstrap.sh <target>` to add only the missing files (`specs/`, `changes/`, `scripts/sdd-check.sh`, `.agents/skills/sdd-change/`, etc.).
3. If `AGENTS.md` already existed, add the SDD check command (`sh scripts/sdd-check.sh`) to its command list, and remove any of its own rules that the appended block now duplicates.
4. **Map, do not bulk-specify.** Add one row to `specs/INDEX.md` per capability the user can name, with its Code paths and Spec `not yet written`. Do not write specs for existing behavior up front: each one is written through the spec-gap path the first time that capability changes. Ask the user for the capability list if the code does not make it obvious.
5. If an existing CI workflow already runs the project's commands, the new `.github/workflows/sdd-check.yml` may drop its `Build, lint, type-check, and test` step; keep the SDD and secret-scan steps.
6. If the existing history already contains secrets, the gitleaks step fails on the first PR. Rotate them, then record accepted findings in a `.gitleaksignore` (fingerprints only, never values).

**Not on GitHub Actions?** Port the two checks to your CI: `sh scripts/sdd-check.sh --strict --diff origin/<base branch>` on merge requests (full history fetched), `sh scripts/sdd-check.sh` on the main branch, and a gitleaks history scan. Then update "Enforced by" in `docs/constitution.md`.

## Boundaries

- Do not create source code, linter, test or stack-specific CI configuration. Those depend on the stack and are a separate step.
- Do not add content to `AGENTS.md` beyond the template and the inputs. It is loaded on every task.
- Do not commit or push unless the user asked.

## What remains after bootstrap

`C-01` (gitleaks history scan), `C-03` (criterion status and spec-to-test links), `C-05` (decision record keeping) and `C-06` (test-weakening guard, `sdd-check.sh --diff` on pull requests) are enforced immediately by `scripts/sdd-check.sh` and `.github/workflows/sdd-check.yml`. `C-02` and `C-04` start as `discipline-only`. The next step, outside this skill, is stack-specific: formatter, linter, type-checker, test runner, a dependency-boundary check (e.g. `import-linter`, `dependency-cruiser`, `ArchUnit`), and branch protection requiring the `SDD Check` workflow (for example `gh api -X PUT repos/<owner>/<repo>/branches/main/protection` with `required_status_checks.contexts=["sdd-integrity"]`). As each lands, update the rule's "Enforced by" and "Status" in the constitution.
