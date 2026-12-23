---
name: sdd
description: Spec-driven change flow. Use before any fix, feature or refactor, and before editing specs/, changes/ or docs/decisions/.
---

# SDD

The main thread decides, sub-agents execute, scripts enforce. `check.py` below means `python3 .agents/skills/sdd/scripts/check.py`; `route.py` means `python3 .agents/skills/model-routing/scripts/route.py`.

| Folder | Holds |
|---|---|
| `specs/<name>.md` | How the project works **now** |
| `changes/<name>.md` | What changed and why, one file per change |
| `docs/decisions/` | Approaches that failed or were rejected, with the code |

Search all three with `check.py find <word>...`. It prints the requirement itself, so opening whole files is rarely needed.

## 1. Size the work

Take the first row that fits.

| Size | When | Path |
|---|---|---|
| **Small** | Up to 2 code files in one module, and requirements, public contracts, data and security stay as they are | Below |
| **Light** | One spec, easy to undo | Steps 2-7; you write the tests |
| **Full** | Everything else | Steps 2-7; every role is a separate agent |

**Small:** do it in the main thread. For a bug, find its requirement, write a test that fails because of the bug, fix the cause, and run `check.py` before you commit. If it outgrows the row, stop and size it again.

## 2. Understand

Run `check.py find` for the feature and read `docs/decisions/INDEX.md`.

- **Full:** grill the user with the `grilling` skill (they may type `/grill-me`). Without that skill, ask in rounds of numbered questions, each with your recommended answer.
- **Light:** ask only when the expected behavior is unclear.

Ask about behavior, contracts, data, security and scope. Settle the rest yourself and list it as assumptions. Done when no open question would change a requirement.

## 3. Write the spec

Create the branch `change/<name>`, run `check.py new change <name>`, fill the file in, and edit `specs/` on the branch.

**Change, don't append.** The spec describes only how the project works now. If the feature exists, edit its requirement in place and replace the old text. Add a requirement only for behavior that none covers. Delete what no longer applies. The old text and the reason go under "Before and after" in the change file; a new spec file starts from `templates/spec.md`.

- One requirement is one rule. Each criterion is one WHEN/THEN that a test can check.
- IDs stay with their requirement forever; a new one takes the next free number.
- A new or changed criterion is `[planned]`. The others are `[verified]` or `[untested: reason]`.
- Put names and signatures that tests and code share under "Design".

Show the user the summary and the `specs/` diff (a new file in full). Only their explicit yes to that diff is approval; agreement during grilling is not. Then write the date after `Approved:` and commit.

## 4. Tests first

- **Light:** write them yourself. **Full:** `route.py tests --change <name>`.
- Run `check.py lock <name>`. It proves they fail and freezes them. Read its output: they must fail because the behavior is missing. Commit.
- If a frozen test turns out wrong, write what is wrong under "Design". Correct it the same way it was written, run `check.py lock <name> --reason "..."`, commit, and start step 5 again without recording a verdict: the interrupted run is replaced.

## 5. Code

`route.py code --change <name>`, or `complex` when it spans several modules, concurrency or a hard algorithm. Commit the result.

## 6. Review

`route.py review --change <name>`. It picks another model family. Judge each finding against the spec, then record the verdict once, for code and review together: `route.py result <name> pass` or `fail`. Use `fail` without a review when the implementer could not finish.

After `fail`, go back to step 5 and add the accepted findings to the change file's "Design"; `route.py` moves up to a stronger model. After two failures it stops, and the user decides.

## 7. Finish

1. Set the criteria to `[verified]`, each followed by `Test: path::test_name`.
2. Write a decision for every approach that failed twice, was reverted or was replaced: `check.py new decision "<title>"`. Show the wrong lines beside the right ones when the wrong code looks correct, misuses a library or gives a misleading error. For a choice of tool or design, delete the code parts.
3. Run `check.py` until it reports 0 errors, and answer each warning. "Only grew" means: look again for a requirement to edit instead.
4. Commit and open the pull request. It is merged with a merge commit, which keeps the hashes in decisions valid.

Commit every step of a change with `git commit -m "<what>" -m "Change: <name>"`; `git log --grep "Change: <name>"` lists them.
