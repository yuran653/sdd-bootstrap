---
name: compact-spec
description: Shortens a capability spec without losing meaning, mostly by merging repeated wording. Use only when the user asks to compact a spec.
disable-model-invocation: true
---

# Compact a spec

Input: one or more capabilities. With none given, run `sh scripts/sdd-check.sh`, offer the specs it reports as too large, and ask.

Start from a clean git tree, with no open change in `changes/` for that capability. Work on one spec at a time.

## What may change

- **Merge repetition:** say a shared condition once, in the requirement's statement, and drop it from its criteria.
- **Point instead of repeat:** a rule another requirement owns becomes a reference to its ID.
- **Shorten:** cut filler, restated context and history. Move nothing out of the spec.
- **Index:** give every requirement an `Index: <term>, <term>` line with 2 to 6 words someone would search for.

## What may not change

- Every requirement and criterion ID, status and `Test:` line.
- Every number, limit, name and `code` value.
- Every condition, exception, actor and result. If you are unsure a phrase matters, keep it.

Two criteria that state the same thing are not merged here, because tests cite their IDs. List them for the user; merging them is a normal change through `.agents/skills/sdd-change/SKILL.md`.

## Steps

1. Rewrite `specs/<capability>/spec.md`.
2. Run `sh scripts/sdd-check.sh --compact specs/<capability>/spec.md` and fix everything it lists.
3. Have a second agent compare old (`git show HEAD:specs/<capability>/spec.md`) with new and list every condition, exception or result that was lost, weakened or added. Route it by `.agents/skills/model-routing/SKILL.md` where that applies. Without sub-agents, do the comparison yourself, criterion by criterion, and say so. Fix and repeat until the list is empty.
4. Show the user the size before and after, what was merged, and the duplicate criteria found. Stop for approval.
5. After approval, commit that spec alone: `sdd:compact <capability>: <what was merged>`. CI repeats step 2 on the commit.
