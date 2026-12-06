# sdd-bootstrap

A reusable skill that sets up a spec-driven structure for coding agents in a new or existing repository, from one prompt. It is stack-agnostic: it creates documents, folders, and SDD checks, not code or tooling.

## Use

1. Put this repository where your agent can read it, for example `~/.agents/skills/sdd-bootstrap`.
2. In the project's repository, give the agent one prompt:

```
Read ~/.agents/skills/sdd-bootstrap/SKILL.md and bootstrap this repository.
Project: <name>
Purpose: <one or two sentences>
Stack: <languages, frameworks, storage>
Build: <command>
Lint: <command>
Type-check: <command>
Test: <command>
Single test: <command with {path} and {name}, optional>
CI: github | gitlab | none
Modules: <name - responsibility - may depend on>, ...
```

Agents with skill discovery can be asked simply to "bootstrap this repository with sdd-bootstrap" plus the same inputs. Anything you leave out is written as `[TODO-CLARIFY: ...]`, never guessed.

For **existing (brownfield) repositories**, preview first with `sh scripts/bootstrap.sh --dry-run <target>`—existing files are never overwritten; only missing SDD scaffolding is added, plus a marked SDD block appended to an existing `AGENTS.md` and an `@AGENTS.md` import to an existing `CLAUDE.md` or `GEMINI.md`. Existing capabilities are mapped in `specs/INDEX.md`; their specs are written the first time they change.

## What it creates

| Path | Role |
|---|---|
| `AGENTS.md` | Entry file every agent loads: commands, map, read order, the few universal rules |
| `CLAUDE.md` | Redirect to `AGENTS.md` for Claude Code |
| `GEMINI.md` | Redirect to `AGENTS.md` for Gemini and Antigravity |
| `docs/architecture.md` | Modules and allowed dependency directions |
| `docs/constitution.md` | Non-negotiable rules, each with what enforces it |
| `docs/decisions/` | Decision records and an index with a binding "Do not" list |
| `specs/` | One spec per capability, describing current behavior |
| `changes/` | One folder per change in progress; finished ones move to `changes/archive/` |
| `scripts/sdd-check.sh` | SDD integrity check: criterion statuses and test links, dated drift, indexes, budgets, module dependencies, decision records, model routing; `--diff` for PR guards; `--red-green` proves new tests fail without the change; `--affected` maps files to capabilities |
| `scripts/protect-branch.sh` | One-time GitHub branch protection (C-02), run by an admin |
| `.github/workflows/sdd-check.yml` or `.gitlab-ci.yml` | CI: `sdd-check.sh --strict --diff` on PRs, a gitleaks history scan, the project's commands, then red-green |
| `.agents/skills/model-routing/` | Mandatory sub-agent routing (C-07): model and effort per task tier, delegation locked to the session's pool, hard stop on model limits |
| `.agents/skills/sdd-change/` | Router with bug/refactor paths and test rules (`SKILL.md`); requirement and decision rules (`authoring.md`); Full cycle (`cycle.md`); templates (Light steps live in `assets/change.md`) |

## How the structure works

- **State and history are separate.** `specs/<capability>/spec.md` says what is true now. `changes/<slug>/` holds either a single `change.md` (Light behavior changes) or a proposal, design, tasks, and delta specs (Full behavior changes). Archiving merges the deltas into the spec and moves the folder to `changes/archive/`.
- **Proportional ceremony.** Typos, covered bugs, local refactors, and disposable spikes skip spec deltas; small reversible behavior changes use a single `change.md` and can escalate in-place if scope grows; a pre-authorized one-requirement change can skip the folder with an `sdd:light` commit.
- **Rework does not multiply specs.** Debugging and refactoring amend the open change, or go through the bug-fix and refactor paths, which create no spec.
- **Rejected approaches are remembered.** A reversed approach gets a decision record and a "Do not" line that agents must read before planning.
- **The always-loaded file stays thin.** Process detail lives in the `sdd-change` skill and is loaded only when needed; a bug fix reads `SKILL.md` alone (~3.9KB), a Light change adds `authoring.md` and `assets/change.md` (~7.4KB), and only Full changes read `cycle.md` (~11.5KB).
- **Checks are executable, not advisory.** Every rule marked `enforced` fails `sdd-check.sh`; pull-request guards run through the same script (`--diff`), so they can be run locally before pushing.

## After bootstrap

`C-01` (secret scan), `C-03` (criterion status and spec-to-test links, red-green when a single-test command is given), `C-04` (module-path heuristic), `C-05` (decision record keeping), `C-06` (test-weakening guard) and `C-07` (model-routing structure and pool isolation; keep its "Models as of" date current) are enforced out of the box. `C-02` needs an admin to run `sh scripts/protect-branch.sh` once (GitHub) or protect the branch in GitLab. Add the stack-specific enforcement yourself: formatter, linter, type-checker, tests, and a dependency-boundary tool for relative imports.

## Layout of this repository

```
SKILL.md              the bootstrap procedure
scripts/bootstrap.sh  copies assets/project/ and assets/ci/<ci>/ into a target, fills --set placeholders (--dry-run supported, never overwrites)
scripts/check.sh      verifies placeholders and AGENTS.md/CI command parity, lists TODO-CLARIFY items, scans history for secrets, runs sdd-check.sh
scripts/test.sh       self-test: fixture repositories, asserted exit codes (dash, bash, busybox in CI)
scripts/e2e.sh        bootstraps a repository and runs the generated GitHub workflow's steps against real PR branches
assets/project/       the tree copied into the new project
assets/ci/            CI templates: github/, gitlab/
```
