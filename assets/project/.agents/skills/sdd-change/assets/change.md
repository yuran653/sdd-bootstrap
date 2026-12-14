# Change: <short title>

> **Light change steps.** Delete this block when the proposal is written.
> 1. Read the requirements you will touch (`sh scripts/sdd-check.sh --index <word>`, `--show <ID>`) and `docs/decisions/INDEX.md`. Fill the sections below following `authoring.md`.
> 2. Stop for explicit approval, unless the user's first prompt pre-authorized this change and no `[TODO-CLARIFY]` remains. A PR containing only this folder is a valid way to ask.
> 3. Implement and test per "Test rules". Keep the checklist and Handoff current.
> 4. Scope grows (another module, a public contract, a rejected alternative)? Add `design.md` and `tasks.md` here, read `cycle.md`, and stop for approval again.
> 5. Archive in the same branch: merge the delta into `specs/<capability>/spec.md` with each criterion's real status, update its Code paths in `specs/INDEX.md`, move this folder to `changes/archive/YYYY-MM-DD-<slug>/`.
>
> Pre-authorized and only one requirement added or modified in one spec? You may skip this folder: change spec, code and tests in commits whose message starts `sdd:light <slug>: <why>`. CI rejects an `sdd:light` PR that touches more.

## Why

<One or two sentences: why this change is needed.>

## Capability & scope

- **Capability:** `<capability>` (existing; for a new one add the line ``New capability: `<capability>` - <reason>; ruled out: <capabilities considered>``)
- **Out of scope:** <what this change deliberately does not touch>
- **Open questions:** none (or `[TODO-CLARIFY: <question>]`)

## Spec delta

### ADDED

### R-<capability>-NN: <short name>

Index: <term>, <term>

<One statement, observable from outside: condition, behavior, result. No implementation detail.>

- **R-<capability>-NN.a** [untested: pending implementation] WHEN <condition> THEN <observable result>.
  Test: `<path to test>::<test name>`

### MODIFIED

None.

### REMOVED

None.

## Checklist

- [ ] Tests cite each criterion ID and fail when it is violated.
- [ ] All commands in `AGENTS.md` pass.
- [ ] Delta merged, folder archived, `sh scripts/sdd-check.sh` passes.

## Handoff

- **Current step:** <proposal / implementing / verifying / archiving>
- **Last passing check:** <command and result, or none yet>
- **Blockers / gotchas:** none
