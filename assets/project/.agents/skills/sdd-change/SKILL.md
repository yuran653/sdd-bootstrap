---
name: sdd-change
description: The change cycle for this repository - how to classify, propose, get approval for, implement, verify and archive a change, and how to record a reversed approach. Use when a task adds, changes or removes observable behavior, fixes a bug, or refactors across modules.
metadata:
  version: "0.7.0"
---

# Change cycle

- **State:** `specs/<capability>/spec.md` says what the capability does now. It changes when a change is archived, or when a bug fix updates a criterion's status and test.
- **Change:** `changes/<slug>/` describes one unit of work against that state.

Read only what your path needs. Templates are in `assets/`. Find the capability that owns a file with `sh scripts/sdd-check.sh --affected <path>...`.

## Classify the work

| The work is | Path |
|---|---|
| Typo, formatting, comment, mechanical rename | No cycle. Make the edit. |
| **Spike:** time-boxed exploration of unknowns | Disposable branch or scratch directory, no spec, never merged to `main`. To keep it, take the Light or Full path. |
| **Bug:** code disagrees with an existing acceptance criterion | "Bug path" below. |
| **Refactor:** no observable behavior changes | "Refactor path" below. |
| **Light:** single capability, reversible, no public contract or schema change | Copy `assets/change.md` to `changes/<slug>/change.md` and follow the steps in it. |
| **Full:** crosses modules, changes a public API/contract, data/schema, security/billing, or several capabilities | Read `cycle.md` next to this file. |
| **Spec gap:** behavior that no spec states | Light or Full by scope; the delta writes the requirement down for the first time. |

If you cannot tell which row applies, ask. Every path ends by running all commands in `AGENTS.md` and reporting what changed, how it was verified, and any `untested`, `drift` or `[TODO-CLARIFY]`.

## Bug path

1. Find the violated criterion in `specs/<capability>/spec.md`.
2. Write or repair its test so it fails on the current code (see "Test rules").
3. Fix the code with the smallest sufficient change.
4. Set the criterion to `[verified]` with its `Test:` line. Change nothing else in the spec.

If the fix would change what the criterion says, it is not a bug: take the Light or Full path.

## Refactor path

1. The tests covering the touched code pass before you start; do not change their assertions.
2. Crossing module boundaries: write `changes/<slug>/design.md` from `assets/design.md`, get approval, and move it to `changes/archive/YYYY-MM-DD-<slug>/` when done.
3. Replacing an implemented approach: write a decision record (see "Decisions").

## Writing requirements

- One requirement is one statement observable from outside: condition, behavior, result. "Improve", "optimize" and "make robust" are not requirements; restate them as something a test can fail.
- No implementation detail in a spec or delta; that belongs in `design.md`.
- IDs: requirement `R-<capability>-NN`, criterion `R-<capability>-NN.a`, `.b`. Take the next free number; never reuse one.
- Every requirement has at least one criterion written WHEN / THEN, with a status: `[verified]`, `[untested: <reason>]` or `[drift: <reason>]`.
- Unknowns are written `[TODO-CLARIFY: <question>]` and asked. The spec is never rewritten to match code; a disagreement is a bug or a proposed change.

## Test rules

- Each new or modified criterion has a test that fails when the criterion is violated, is named after the behavior, and cites the criterion ID.
- Under the criterion write `Test: <path>::<test name>`. `sdd-check.sh` checks that the file has both the ID and the name.
- `[untested: <reason>]` on a new or modified criterion is a reviewed exception, never a way through verification.
- Tests are deterministic: control network, time and randomness.
- Never weaken, skip or delete a test to make it pass. CI fails when tests stop citing a criterion, or a skip is added, unless the spec adds, removes or rewords that criterion. Changing only its status does not count.

## Decisions

Write `docs/decisions/ADR-NNNN-<slug>.md` from `assets/adr.md` and add its row to `docs/decisions/INDEX.md` when the design picks between alternatives a later session could choose differently, or when an implemented approach is replaced. For a replacement, add `- Do not <approach>: <reason>. (ADR-NNNN)` to the index's "Do not" list and set the overturned ADR's status to `superseded by ADR-NNNN`; `sdd-check.sh` checks both.

Check every design against the "Do not" list first. If the best design contradicts a line, propose a superseding decision and wait for approval.

## Drift found along the way

Spec, code and tests disagreeing outside your change: report it; do not fix it silently or edit the spec to match the code. If it is not fixed now, set the criterion to `[drift: <one-line reason>]`. Drift is listed on every check run and does not block unrelated pull requests.
