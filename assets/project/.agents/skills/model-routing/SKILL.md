---
name: model-routing
description: Picks the Claude or Gemini model, effort and brief for a sub-agent. Read before the first delegation of a session. OpenCode sessions and sub-agents do not use it.
---

# Model routing

Models as of: 2026-12-16

For the main session only, on a Claude or Gemini model; Sonnet is the intended orchestrator. An Orchestrator-mode session, or an orchestrator session that is itself a Claude model inside Antigravity, is unsupported: report it and do not delegate. Sub-agents may run Claude models in Antigravity (family `agy-claude`), but never Opus.

Delegate without asking. Do it inline only when it is a single quick command or read.

## 1. Pick the tier

Take the first row that fits. Security and money are always tier 1 high, even in a small diff.

| Tier | Effort | Work | Models |
|---|---|---|---|
| 1. High stakes | high | Specs, design, security, money, data migrations, hard bugs | `claude-opus-5-5` or `gemini-4-neon` |
| 1. High stakes | medium | Code review, refactor plans, production CI, complex logic with a clear spec | `claude-opus-5-5` or `gemini-4-neon` |
| 1. High stakes | low | Review of a small diff, recording a decision already made, checking a compacted spec | `claude-opus-5-5` or `gemini-4-neon` |
| 2. Everyday | medium | Features, refactor edits, tests for spec criteria, reading large logs or many files | `claude-sonnet-5-5` or `gemini-4-hydrogen` |
| 3. Mechanical | low | Small edits, mechanical tests, docs, changelogs, commit messages | `claude-haiku-5-5` |

## 2. Pick the family by quota

Before each delegation, or once per batch of parallel ones, run `sh .agents/skills/model-routing/quota.sh` and obey its last line. For tier 1 run `quota.sh claude gemini` instead: Opus is not used through Antigravity.

- `use: <family>`: take that family's model from the row. `agy-claude` takes the `claude-*` model, run through `delegate_task`.
- `stop: ...`: delegate nothing. Report the reset time.
- `ask: ...`: ask the user which family to use.

Tier 3 has only direct Claude (no Haiku in Antigravity): run `quota.sh claude`. Without T3's `delegate_task` tool only your own family is reachable (`agy-claude` is not): run `quota.sh <your family>`, and in a Gemini session do tier 3 work inline.

Start your own family with the native sub-agent tool (model and effort), the others with `delegate_task`: provider `claudeAgent` (`claude`) or `antigravity` (`gemini`, `agy-claude`), effort as the model's option (`thought_level` for Antigravity).

## 3. Write the brief

A sub-agent gets these six items and nothing else: no conversation, no history, no pasted specs.

1. Goal, in one or two sentences.
2. Requirement IDs. It reads them with `sh scripts/sdd-check.sh --show <ID>`.
3. Files it may change.
4. "Do not" decisions that apply.
5. Command that proves the work is done.
6. What to report back, in 15 lines or fewer.

Add: "You are a sub-agent: do not read the model-routing file and do not start sub-agents."

## 4. When it goes wrong

- **Work fails review or its check:** rerun it one table row higher, with the failure in the brief. Failing at tier 1 high stops the flow.
- **A model hits a limit mid-task** (rate, quota, context, unavailable, unsupported effort): stop the whole flow. Do not retry, switch models or finish inline. Save progress in the change's Handoff and report:

```
STOP: <task> | <model> [<effort>] | <limit, reset time> | done: <finished> | left: <remaining>
```
