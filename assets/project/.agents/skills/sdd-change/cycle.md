# Light and Full cycle

Steps 1 to 7 for Light and Full behavior changes. Classification, test rules, decisions and drift are in `SKILL.md` next to this file.

## 1. Read

`specs/INDEX.md`, the spec of each capability you will touch, `docs/decisions/INDEX.md`, and the neighboring code and tests. Read `docs/architecture.md` if modules or their dependencies change.

## 2. Propose

Create `changes/<slug>/`, where `<slug>` is a short kebab-case phrase starting with a verb (`add-csv-export`). Read only the template(s) for your path.

- **Light:** fill `changes/<slug>/change.md` from `assets/change.md`: intent, scope, `ADDED`/`MODIFIED`/`REMOVED` delta, verification plan, handoff.
- **Full:** fill four files from `assets/`:

| File | Content |
|---|---|
| `proposal.md` | Why, what changes as observable behavior, capabilities affected, out of scope, open questions. |
| `specs/<capability>/spec.md` | The delta for each affected capability: ADDED, MODIFIED, REMOVED requirements only. Not a copy of the whole spec. |
| `design.md` | How: modules and files touched, contract and data changes, alternatives rejected, and which test verifies each criterion. |
| `tasks.md` | Ordered tasks, each one independently verifiable step with its own check, and the handoff. |

**In-place escalation:** if a Light change grows (crosses a module boundary, touches a public contract, or needs a rejected-alternative decision), add `design.md` and `tasks.md` to the same folder and return to step 3. Never open a second change folder.

Writing requirements:

- One requirement is one statement, observable from outside: condition, behavior, result. "Improve", "optimize" and "make robust" are not requirements; restate them as something a test can fail.
- No implementation detail in a spec or delta. Class names, functions and libraries belong in `design.md`.
- IDs: requirement `R-<capability>-NN`, criterion `R-<capability>-NN.a`, `.b`, and so on. Take the next free number in that capability's spec. IDs are never reused.
- Every requirement has at least one acceptance criterion written as WHEN / THEN.
- Unknowns are written `[TODO-CLARIFY: <question>]` and asked, not assumed.
- The spec is not rewritten to match existing code. If they disagree, that is a bug or a proposed change, and you say which.

## 3. Approval gate

Present the change folder and stop. Implement only after explicit approval. If the approver changes the proposal, update the files first. A pull request that contains only the change folder is a valid way to ask: CI passes it, and fails only when code merges while the folder is unarchived.

**Pre-authorized Light changes:** if the user's initial prompt explicitly asked to propose and implement a bounded Light change, and no `[TODO-CLARIFY]` remains, go to step 4. Full changes and any in-place escalation always stop for approval.

## 4. Implement

One task at a time, smallest sufficient change. Tick tasks in `tasks.md` (or the checklist in `change.md`) and keep the Handoff block current: a new session resumes from it.

**Everything discovered while the change is open stays in this change.** Debugging, rework and a changed approach amend this folder's files. Never open a second change folder or write another spec for the same unit of work. If the observable behavior in the delta has to change, go back to step 3.

Problems outside the change's scope are reported, not fixed.

## 5. Verify

Run every command in `AGENTS.md`, including `sh scripts/sdd-check.sh`. A check you invented does not count. Apply the test rules in `SKILL.md`.

## 6. Archive

In the same branch as the code, after verification.

1. Merge each delta (from `change.md`, or the folder's `specs/<capability>/spec.md`) into `specs/<capability>/spec.md`:
   - **ADDED:** append the requirement. For a new capability, create the spec from `assets/spec.md` and add its row, with Code paths, to `specs/INDEX.md`.
   - **MODIFIED:** replace the whole requirement block with the same ID.
   - **REMOVED:** delete the block.
   - Leave everything the delta does not mention untouched.
2. Give each affected criterion the status step 5 actually showed:
   - `[verified]` with `Test: <path>::<test name>`: the test fails when the criterion is violated and cites the ID.
   - `[untested: <reason>]`: approved exception only.
   - `[drift: <reason>]`: the code is known to disagree and the fix is pending.
3. Update the Code paths in `specs/INDEX.md` if the change moved or added code for a capability.
4. Move the folder to `changes/archive/YYYY-MM-DD-<slug>/`.
5. Re-run `sh scripts/sdd-check.sh`.

After archiving, the spec is the only description of current behavior. The archive answers when and why it changed; do not read it to learn what the system does.

## 7. Report

Requirements touched, what changed, how it was verified, what is `untested` or `drift` and why, open `[TODO-CLARIFY]` items, and unrelated problems noticed.
