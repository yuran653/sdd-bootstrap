# Constitution

Rules {{PROJECT_NAME}} does not trade off. Each rule names what enforces it.

- **Status `enforced`:** a check fails when the rule is broken. Breaking it is a failed build, not a judgment call.
- **Status `discipline-only`:** nothing fails automatically. If a task seems to require breaking the rule, stop and ask; never break it silently.
- Rules are added, changed or removed only with explicit human approval, recorded as a decision in `docs/decisions/`.
- An approved exception is recorded in the "Exceptions" section below, with the date and who approved it.

## Rules

| ID | Rule | Enforced by | Status |
|---|---|---|---|
| C-01 | No secrets (keys, tokens, passwords, certificates, `.env` contents) in the repository or its history. | gitleaks secret-scan step in CI (history scan, blocking) | enforced |
| C-02 | `main` changes only through a pull request whose checks pass. | [TODO-CLARIFY: run `sh scripts/protect-branch.sh` (GitHub) or protect the branch in GitLab] | discipline-only |
| C-03 | A change to observable behavior has a spec delta in the spec that already owns the behavior, and every new acceptance criterion has a test or is marked `untested` with an approved reason. | `scripts/sdd-check.sh` (CI): criterion status and test links, a stated reason for each new capability, index terms, lossless `sdd:compact` commits + review of the change folder | enforced |
| C-04 | Dependencies between modules follow `docs/architecture.md`. | `scripts/sdd-check.sh`: module files may not name a disallowed module's path; add a stack tool (import-linter, dependency-cruiser, ArchUnit) for relative imports | enforced (heuristic) |
| C-05 | When an implemented approach is replaced, the reason is recorded as a decision with a "Do not" line in `docs/decisions/INDEX.md`. | `scripts/sdd-check.sh`: ADR "Do not" lines reach the index, superseded ADRs are marked + review | enforced (record keeping); review (whether a record was needed) |
| C-06 | Tests are not weakened or deleted to make them pass. A test changes only when the spec it verifies changed. | `scripts/sdd-check.sh --diff` in CI (blocking on pull requests) + review | enforced |
| C-07 | Outside OpenCode, sub-agents run on the model `.agents/skills/model-routing/SKILL.md` picks, never on a family close to its quota; a limit hit mid-task stops the flow. | `scripts/sdd-check.sh`: tier table structure and model families; delegation itself by discipline | enforced (structure); discipline-only (delegation) |

Add project-specific rules below C-07. IDs are never reused.

## Exceptions

None.
