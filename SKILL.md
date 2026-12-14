---
name: sdd-bootstrap
description: Bootstraps a spec-driven repository structure for coding agents - AGENTS.md entry file, constitution, architecture doc, capability specs, change folders, decision log, integrity check, CI (GitHub or GitLab), and the change-cycle, model-routing and compact-spec skills. Use when asked to bootstrap, initialise or set up SDD or an agent-ready structure in an empty or existing repository, or to re-bootstrap one set up earlier. Stack-agnostic - creates documents, folders and SDD checks only, no source code or toolchain.
metadata:
  version: "0.9.0"
---

# sdd-bootstrap

Copies a spec-driven structure into a repository and fills in the project's values. Templates are copied, never rephrased.

**Is the target empty** (nothing but `.git`, a README, a license or a `.gitignore`)? Follow the steps below. Otherwise read `existing-repo.md`, next to this file, first.

## Inputs

Only the name and the purpose are required; ask for them in one message if they are missing. Pass the rest only when the user gave it. Never invent a value or derive a command from what is usual for the stack.

| Input | Option | When not given |
|---|---|---|
| Project name | `--set PROJECT_NAME=` | ask |
| Purpose, one or two sentences | `--set PROJECT_PURPOSE=` | ask |
| Stack | `--set STACK=` | `not set` |
| Build, lint, type-check, test commands | `--set CMD_BUILD=`, `CMD_LINT=`, `CMD_TYPECHECK=`, `CMD_TEST=` | `not set` in `AGENTS.md`, absent from CI; the check asks for them once code appears |
| Single-test command, e.g. `pytest {path}::{name}` | `--set CMD_TEST_ONE=` | the red-green check stays off |
| CI: `github`, `gitlab` or `none` | `--ci` | `github` |
| GitLab image with the toolchain | `--set CI_IMAGE=` | `alpine:3.20` |

An explicitly empty command (`--set CMD_LINT=`) means the project has none: its line is deleted.

## Steps

1. Run `sh <this-skill-dir>/scripts/bootstrap.sh --ci <ci> --set PROJECT_NAME='...' --set PROJECT_PURPOSE='...' ... <target>`. It creates the files, and runs `git init -b main` when the target is in no repository.
2. If modules were given, replace the `[TODO-CLARIFY]` row in `docs/architecture.md`: backticked paths, dependencies as module names or `-`.
3. If a stack was given, create `docs/decisions/ADR-0001-stack.md` from `.agents/skills/sdd-change/assets/adr.md` and add its row to `docs/decisions/INDEX.md`. Write rejected alternatives only if the user named them; otherwise `[TODO-CLARIFY: alternatives considered]`.
4. Run `sh <this-skill-dir>/scripts/check.sh <target>`. It must pass.
5. Report the files created, each open `[TODO-CLARIFY]`, any secret-scan finding (fingerprints only, never values), and what is left for a human:
   - The first commit.
   - C-02: on GitHub an admin runs `sh scripts/protect-branch.sh` once. On GitLab, protect the branch and require passing pipelines and one approval.
   - A formatter, linter, type-checker, test runner and dependency-boundary tool, once there is a stack. As each lands, update "Enforced by" in `docs/constitution.md`.

## Boundaries

- Create no source code and no linter, test or stack-specific CI configuration.
- Add nothing to `AGENTS.md` beyond the template and the inputs. Every session loads it.
- Do not commit, push, create a remote or run `scripts/protect-branch.sh`.
