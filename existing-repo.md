# Existing repositories

Two cases. `specs/INDEX.md` and `scripts/sdd-check.sh` both present: **re-bootstrap**. Otherwise: **first bootstrap**. Inputs and boundaries are in `SKILL.md`. Work on a branch.

## First bootstrap

1. Run `bootstrap.sh --dry-run` with the real options. Show what would be created, appended and skipped, and ask before proceeding.
2. Run it for real. Existing files are never overwritten. `AGENTS.md` gets the marked SDD block; `CLAUDE.md` and `GEMINI.md` keep their content and get an `@AGENTS.md` line.
3. If `AGENTS.md` already existed, add `sh scripts/sdd-check.sh` to its commands. Remove its own rules that the block now duplicates.
4. **Map, do not bulk-specify.** Add one row to `specs/INDEX.md` per capability the user can name, with Code paths and Spec `not yet written`. A spec is written when its capability first changes. If specs in another layout exist, restructure them as below.
5. If an existing CI already runs the project's commands, drop the new file's project-checks step; keep the SDD and secret-scan steps.
6. Run `check.sh`. If it reports secrets in the history, tell the user now: CI fails until each is rotated and its fingerprint is in `.gitleaksignore`. Adding fingerprints is the user's decision.

## Re-bootstrap

1. With a clean work tree, run `bootstrap.sh --refresh --dry-run`, then `bootstrap.sh --refresh`, with the same `--ci` as before and the commands from `AGENTS.md` as `--set` options. It replaces only this skill's scripts, skills and `AGENTS.md` block. Report local edits it replaced (`git diff`).
2. It prints how the CI file differs from the template. Propose the lines worth taking; apply them after approval.
3. It never touches `docs/`. The C-03 and C-07 rows of `docs/constitution.md` may describe older rules: show the template's rows, and change them only with approval, recorded as a decision.
4. Run `sh scripts/sdd-check.sh`, report what it finds, and ask whether to restructure the specs.

## Restructure the specs

Wait until `changes/` holds no open change. Then show a plan and stop for approval:

| Old spec | Goes to capability | Requirements | Why |
|---|---|---|---|

- **Merge by behavior.** Specs named after tickets or dates (`008-...`) go to the capability that owns the behavior. Split a spec only when it holds two behaviors a user would name separately.
- **Keep every ID, status, `Test:` line and number,** also when a requirement moves, so tests still match. Where two specs contradict each other, ask; do not choose.
- Plans, task lists and other ticket files move to `changes/archive/`.

After approval:

1. Move the requirements, one commit per target capability. Give each an `Index:` line. Update `specs/INDEX.md` with Code paths, and links to the old files elsewhere in the repository.
2. Put a line in each commit message: ``New capability: `<name>` - <reason>; ruled out: <capabilities considered>``.
3. Requirements not in the `### R-<capability>-NN:` form stay searchable, but criteria not in the `- **R-<capability>-NN.a** [status]` form are not checked against tests. Convert a requirement when it next changes.
4. Run `sh scripts/sdd-check.sh --diff <base>`. Then offer `/compact-spec` for each spec it reports as too large.

## Other CI systems

Port the GitLab file's three jobs: `sh scripts/sdd-check.sh --strict --diff origin/<target branch>` on merge requests with full history, `sh scripts/sdd-check.sh` on the main branch, and the gitleaks history scan. Then update "Enforced by" in `docs/constitution.md`.
