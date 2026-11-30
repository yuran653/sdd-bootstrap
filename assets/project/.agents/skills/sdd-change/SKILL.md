---
name: sdd-change
description: The change cycle for this repository - how to classify, propose, get approval for, implement, verify and archive a change, and how to record a reversed approach. Use when a task adds, changes or removes observable behavior, fixes a bug, or refactors across modules.
metadata:
  version: "0.6.0"
---

# Change cycle

Two kinds of files, never mixed:

- **State:** `specs/<capability>/spec.md` says what the capability does now. It changes only when a change is archived, or when a bug fix updates a criterion's status and test.
- **Change:** `changes/<slug>/` describes one unit of work against that state.

This file covers classification, the bug and refactor paths, test rules, decisions and drift. The Light and Full cycle is in `cycle.md` next to this file; read it only when you take one of those paths. Templates are in `assets/`.

To find the capabilities a file belongs to: `sh scripts/sdd-check.sh --affected <path>...`.

## Classify the work

| The work is | Path |
|---|---|
| Typo, formatting, comment, mechanical rename | No cycle. Make the edit. |
| **Spike / prototype:** time-boxed exploration to resolve unknowns | Disposable branch or scratch directory. No spec. Never merge it to `main`; if kept, take the Light or Full path to write the real spec first. |
| **Bug:** code disagrees with an existing acceptance criterion | "Bug path" below. No change folder, no delta. |
| **Refactor:** no observable behavior changes | "Refactor path" below. No delta. |
| **Light behavior change:** single capability, reversible, no public contract or schema change | Read `cycle.md`. One file: `changes/<slug>/change.md`. |
| **Full behavior change:** crosses modules, changes a public API/contract, data/schema, security/billing, or touches several capabilities | Read `cycle.md`. Four files: `proposal.md`, delta `spec.md`, `design.md`, `tasks.md`. |
| **Spec gap:** the code does something, or a bug report expects something, that no spec states | Light or Full by scope. The delta writes the requirement down for the first time. |

If you cannot tell which row applies, ask.

## Bug path

1. Find the violated criterion in `specs/<capability>/spec.md`.
2. Write or repair the test for it so that it fails on the current code (see "Test rules").
3. Fix the code with the smallest sufficient change.
4. In the spec, set the criterion to `[verified]` with its `Test:` line. Change nothing else in the spec.
5. Run every command in `AGENTS.md`. Report the criterion ID, the cause and the test.

If the fix would change what the criterion says, it is not a bug: take the Light or Full path.

## Refactor path

1. Confirm the tests covering the touched code pass before you start.
2. If the refactor crosses module boundaries, write `changes/<slug>/design.md` from `assets/design.md` and get approval first. Archive it as in `cycle.md` step 7, with no spec merge.
3. If it replaces an implemented approach, write a decision record (see "Decisions").
4. Do not change any test's assertions. Run every command in `AGENTS.md`.

## Test rules (all paths)

- Each new or modified criterion has a test that fails when the criterion is violated. Name the test after the behavior and cite the criterion ID in it, so searching for the ID finds the test.
- Under the criterion in the spec, write `Test: <path>::<test name>`. `scripts/sdd-check.sh` checks that the file exists and contains both the ID and the test name.
- Marking a new or modified criterion `[untested: <reason>]` is an explicit, reviewed exception, never a silent way through verification.
- Tests are deterministic: control network, time and randomness.
- Never weaken, skip or delete a test to make it pass. If a test looks wrong, establish whether the spec or the test is wrong, and say so. CI (`sdd-check.sh --diff`) fails when a criterion ID disappears from tests, or a skip is added, without a spec change.

## Decisions

Write a decision record `docs/decisions/ADR-NNNN-<slug>.md` from `assets/adr.md`, and add its row to `docs/decisions/INDEX.md`, when either holds:

- **A real choice:** the design picks between alternatives that a later session could plausibly choose differently.
- **A reversal:** an implemented approach is being replaced. Also add a "Do not" line to the index naming the replaced approach and the reason, and mark any decision it overturns as superseded.

Before proposing a design, check it against the "Do not" list. If the best design contradicts a line there, do not proceed: propose a new decision that supersedes it and wait for approval.

## Drift found along the way

If you find the spec, code and tests disagreeing outside your current change, do not fix it silently and do not edit the spec to match the code. Report it. If it is not fixed now, set the criterion's status to `[drift: <one-line reason>]`. Drift is listed by every `sdd-check.sh` run and does not block unrelated pull requests.
