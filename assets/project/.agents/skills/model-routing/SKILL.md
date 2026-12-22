---
name: model-routing
description: Picks the Claude or Gemini model, effort and brief for a sub-agent. Read before the first delegation of a session. OpenCode sessions and sub-agents do not use it.
---

# Model routing

Models as of: 2026-12-22

For the main session only, on a Claude or Gemini model; Sonnet is the intended orchestrator. An Orchestrator-mode session, or an orchestrator session that is itself a Claude model inside Antigravity, is unsupported: report it and do not delegate. Sub-agents do not run Claude models in Antigravity.

Delegate without asking. Do it inline only when it is a single quick command or read.

## 1. Pick the tier

Take the first row that fits. Security and money are always tier 1, even in a small diff.

| Tier | Effort | Work | Models | Quota command |
|---|---|---|---|---|
| 1. Critical | high | Specs, design, security, money, data migrations, hard bugs | `claude-opus-5-6` | `quota.sh claude` |
| 2. High stakes | medium | Code review, refactor plans, production CI, complex logic with a clear spec | `claude-sonnet-5-6` or `gemini-4-neon` | `quota.sh claude gemini` |
| 2. High stakes | low | Review of a small diff, recording a decision already made, checking a compacted spec | `claude-sonnet-5-6` or `gemini-4-neon` | `quota.sh claude gemini` |
| 3. Everyday | medium | Features, refactor edits, tests for spec criteria, reading large logs or many files | `gemini-helium` | `quota.sh gemini` |
| 4. Mechanical | low | Small edits, mechanical tests, docs, changelogs, commit messages | `claude-haiku-5-5` | `quota.sh claude` |

## 2. Pick the family by quota

Before each delegation, or once per batch of parallel ones, run the row's quota command as `sh .agents/skills/model-routing/quota.sh <families>` and obey its last line.

- `use: <family>`: take that family's model from the row.
- `stop: ...`: delegate nothing. Report the reset time.
- `ask: ...`: ask the user which family to use.

Without T3's `delegate_task` tool only your own family is reachable: run `quota.sh <your family>`. If the row has no model of your family, do the work inline, except tier 1: ask the user.

Start your own family with the native sub-agent tool (model and effort), the other with `delegate_task`: provider `claudeAgent` (`claude`) or `antigravity` (`gemini`), effort as the model's option (`thought_level` for Antigravity).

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
