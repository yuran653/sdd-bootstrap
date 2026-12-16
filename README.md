# sdd-bootstrap

A reusable skill that sets up a spec-driven structure for coding agents in a new or existing repository, from one prompt. An empty repository needs only a name and a purpose. It is stack-agnostic: it creates documents, folders, and SDD checks, not code or tooling.

## Use

1. Put this repository where your agent can read it, for example `~/.agents/skills/sdd-bootstrap`.
2. In the project's repository, give the agent one prompt:

```
Read ~/.agents/skills/sdd-bootstrap/SKILL.md and bootstrap this repository.
Project: <name>
Purpose: <one or two sentences>
```

Optional lines, when you already know them:

```
Stack: <languages, frameworks, storage>
Build: <command>
Lint: <command>
Type-check: <command>
Test: <command>
Single test: <command with {path} and {name}>
CI: github | gitlab | none
Modules: <name - responsibility - may depend on>, ...
```

A command you leave out reads `not set` and is kept out of CI, so CI passes from the first day. Once the repository has code, the SDD check asks for it. Nothing is guessed, and nothing is committed.

**Existing repositories:** files are never overwritten. The agent previews with `--dry-run`, adds the missing files, appends a marked block to your `AGENTS.md`, and adds an `@AGENTS.md` line to your `CLAUDE.md` and `GEMINI.md`.

**Repositories bootstrapped earlier:** ask to "re-bootstrap this repository". `bootstrap.sh --refresh` replaces only this skill's own scripts, skills and `AGENTS.md` block, on a clean git tree. Restructuring old specs is a separate step that needs your approval of a plan. See `existing-repo.md`.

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
| `scripts/sdd-check.sh` | Finds specs (`--index`, `--show`, `--affected`) and checks integrity: criterion statuses and test links, index terms, spec size, dated drift, budgets, module dependencies, decision records, model routing. `--diff` for PR guards; `--red-green` proves new tests fail without the change; `--compact` proves a compaction kept every ID, status, test link and number |
| `scripts/protect-branch.sh` | One-time GitHub branch protection (C-02), run by an admin |
| `.github/workflows/sdd-check.yml` or `.gitlab-ci.yml` | CI: `sdd-check.sh --strict --diff` on PRs, a gitleaks history scan, the project's commands, then red-green |
| `.agents/skills/model-routing/` | Sub-agent routing (C-07): three tiers over Claude and Gemini models (Claude also through Antigravity, never Opus), the family chosen by remaining quota, a six-item brief, and a stop on limits. OpenCode sessions do not use it |
| `.agents/skills/compact-spec/` | `/compact-spec <capability>`: shortens a spec without losing meaning. `.claude/skills/compact-spec/` makes the command visible in Claude Code |
| `.agents/skills/sdd-change/` | Router with bug/refactor paths and test rules (`SKILL.md`); requirement and decision rules (`authoring.md`); Full cycle (`cycle.md`); templates (Light steps live in `assets/change.md`) |

## How the structure works

- **State and history are separate.** `specs/<capability>/spec.md` says what is true now. `changes/<slug>/` holds either a single `change.md` (Light behavior changes) or a proposal, design, tasks, and delta specs (Full behavior changes). Archiving merges the deltas into the spec and moves the folder to `changes/archive/`.
- **Proportional ceremony.** Typos, covered bugs, local refactors, and disposable spikes skip spec deltas; small reversible behavior changes use a single `change.md` and can escalate in-place if scope grows; a pre-authorized one-requirement change can skip the folder with an `sdd:light` commit.
- **Specs are found, not read whole.** Each requirement carries an `Index:` line, like the entries at the back of a book. `sdd-check.sh --index <word>` prints the alphabetical index, and `--show <ID>` prints one requirement.
- **Specs are reused.** A fix or improvement edits the spec that already owns the feature. CI fails when a pull request adds a capability without saying why and which existing ones were ruled out.
- **Specs stay small.** Above 20 KB per spec or 3 KB per requirement the check suggests `/compact-spec`. It commits only after your approval, and CI verifies the commit.
- **Rework does not multiply specs.** Debugging and refactoring amend the open change, or go through the bug-fix and refactor paths, which create no spec.
- **Rejected approaches are remembered.** A reversed approach gets a decision record and a "Do not" line that agents must read before planning.
- **The always-loaded file stays thin.** Process detail lives in the `sdd-change` skill and is loaded only when needed; with `AGENTS.md` and an empty decisions index, a bug fix loads ~7.6 KB, a Light change ~11.7 KB and a Full change ~15.9 KB. The routing file (~3.1 KB) is read only before delegating.
- **Checks are executable, not advisory.** Every rule marked `enforced` fails `sdd-check.sh`; pull-request guards run through the same script (`--diff`), so they can be run locally before pushing.

## After bootstrap

`C-01` (secret scan), `C-03` (criterion status and spec-to-test links, red-green when a single-test command is given), `C-04` (module-path heuristic), `C-05` (decision record keeping), `C-06` (test-weakening guard) and `C-07` (model-routing structure; keep its "Models as of" date current) are enforced out of the box. `C-02` needs an admin to run `sh scripts/protect-branch.sh` once (GitHub) or protect the branch in GitLab. Add the stack-specific enforcement yourself: formatter, linter, type-checker, tests, and a dependency-boundary tool for relative imports.

## Layout of this repository

```
SKILL.md              the bootstrap procedure
existing-repo.md      first bootstrap, re-bootstrap and spec restructuring for repositories with content
scripts/bootstrap.sh  copies assets/project/ and assets/ci/<ci>/ into a target, fills --set placeholders (--dry-run; --refresh updates the skill's own files)
scripts/check.sh      verifies placeholders and AGENTS.md/CI command parity, lists TODO-CLARIFY items, scans history for secrets, runs sdd-check.sh
scripts/test.sh       self-test: fixture repositories, asserted exit codes (dash, bash, busybox in CI)
scripts/e2e.sh        bootstraps a repository and runs the generated GitHub workflow's steps against real PR branches
assets/project/       the tree copied into the new project
assets/ci/            CI templates: github/, gitlab/
```
