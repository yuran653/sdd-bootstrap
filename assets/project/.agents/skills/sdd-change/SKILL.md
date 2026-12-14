---
name: sdd-change
description: The change cycle for this repository - how to classify, propose, get approval for, implement, verify and archive a change, and how to record a reversed approach. Use when a task adds, changes or removes observable behavior, fixes a bug, or refactors across modules.
metadata:
  version: "0.9.0"
---

# Change cycle

- **State:** `specs/<capability>/spec.md` says what the capability does now. It changes when a change is archived, or when a bug fix updates a criterion's status and test.
- **Change:** `changes/<slug>/` describes one unit of work against that state.

Read only what your path needs.

## Reuse the spec

Start every path by finding the requirement that covers the behavior: `sh scripts/sdd-check.sh --index <word>...` or `--affected <path>...`, then `--show <ID>`.

- **A requirement covers it:** fix against it, or MODIFY it.
- **Only its capability exists:** ADD a requirement to that spec.
- **No capability fits:** only then create one, named after the behavior. The change states ``New capability: `<name>` - <reason>; ruled out: <capabilities considered>``; CI fails without it.

Archived changes stay closed. New work on the same feature is a new change against the same spec.

## Classify the work

| The work is | Path | Also read |
|---|---|---|
| Typo, formatting, comment, mechanical rename | No cycle. Make the edit. | - |
| **Spike:** time-boxed exploration of unknowns | Disposable branch or scratch directory, no spec, never merged to `main`. To keep it, take the Light or Full path. | - |
| **Bug:** code disagrees with an existing acceptance criterion | "Bug path" below. | - |
| **Refactor:** no observable behavior changes | "Refactor path" below. | `authoring.md` only if it replaces an approach |
| **Light:** single capability, reversible, no public contract or schema change | Copy `assets/change.md` to `changes/<slug>/change.md` and follow the steps in it. | `authoring.md` |
| **Full:** crosses modules, changes a public API/contract, data/schema, security/billing, or several capabilities | `cycle.md` | `authoring.md` |
| **Spec gap:** behavior that no spec states | Light or Full by scope; the delta writes the requirement down for the first time. | `authoring.md` |

If you cannot tell which row applies, ask. Every path ends by running all commands in `AGENTS.md` and reporting what changed, how it was verified, and any `untested`, `drift` or `[TODO-CLARIFY]`.

## Bug path

1. Find the violated criterion ("Reuse the spec").
2. Write or repair its test so it fails on the current code (see "Test rules").
3. Fix the code with the smallest sufficient change.
4. Set the criterion to `[verified]` with its `Test:` line. Change nothing else in the spec.

If the fix would change what the criterion says, it is not a bug: take the Light or Full path.

## Refactor path

1. The tests covering the touched code pass before you start; do not change their assertions.
2. Crossing module boundaries: write `changes/<slug>/design.md` from `assets/design.md`, get approval, and move it to `changes/archive/YYYY-MM-DD-<slug>/` when done.
3. Replacing an implemented approach: write a decision record as `authoring.md` describes.

## Test rules

- Each new or modified criterion has a test that fails when the criterion is violated, is named after the behavior, and cites the criterion ID.
- Under the criterion write `Test: <path>::<test name>`. `sdd-check.sh` checks that the file has both the ID and the name; with `SDD_TEST_CMD` set, CI also runs the test against the code before your change, where it must fail.
- `[untested: <reason>]` on a new or modified criterion is a reviewed exception, never a way through verification.
- Tests are deterministic: control network, time and randomness.
- Never weaken, skip or delete a test to make it pass. CI fails when tests stop citing a criterion, or a skip is added, unless the spec adds, removes or rewords that criterion. Changing only its status does not count.

## Drift found along the way

Spec, code and tests disagreeing outside your change: report it; do not fix it silently or edit the spec to match the code. If it is not fixed now, set the criterion to `[drift: YYYY-MM-DD <one-line reason>]` with today's date. Drift is listed on every check run, reported once older than 30 days, and does not block unrelated pull requests.
