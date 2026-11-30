# Change: <short title>

> Light behavior change: single capability, reversible, no public contract or schema change.
> If scope grows across modules or contracts, escalate in-place by adding `design.md` and `tasks.md` to this folder.

## Why

<One or two sentences: why this change is needed.>

## Capability & scope

- **Capability:** `<capability>`
- **Out of scope:** <what this change deliberately does not touch>
- **Open questions:** none (or `[TODO-CLARIFY: <question>]`)

## Spec delta

### ADDED

### R-<capability>-NN: <short name>

<One statement, observable from outside: condition, behavior, result. No implementation detail.>

- **R-<capability>-NN.a** [untested: pending implementation] WHEN <condition> THEN <observable result>.
  Test: `<path to test>::<test name>`

### MODIFIED

None.

### REMOVED

None.

## Verification plan

- [ ] Implement change and add/update tests citing each criterion ID (`R-<capability>-NN.x`).
- [ ] Run all commands in `AGENTS.md` (including `sh scripts/sdd-check.sh`).
- [ ] Merge delta into `specs/<capability>/spec.md`, archive this folder, and re-run `sh scripts/sdd-check.sh`.

## Handoff

- **Current step:** <proposal / implementing / verifying / archiving>
- **Last passing check:** <command and result, or none yet>
- **Blockers / gotchas:** none
