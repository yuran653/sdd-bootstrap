---
name: model-routing
description: Mandatory sub-agent model routing for T3 Code sessions on Anthropic, Antigravity and OpenCode. Read at session start, before any other work. Picks the model and effort for every sub-agent by task tier and domain, locks delegation to the session's own pool, and stops the flow when a model hits a limit.
---

# Model routing

Models as of: 2026-12-08

Read this file at session start. It applies to every sub-agent, at every depth. When the model catalog changes, update the tables and the date above; `scripts/sdd-check.sh` checks this file's structure and warns when the date is older than 90 days. In T3 Code, `orchestrator_capabilities` lists the current catalog.

## 1. Find your pool

A pool is a harness plus a model family. A session delegates only to models of its own pool. There are no exceptions: not for a missing model, not for a limit, not when the user names a model from another pool.

| Pool | Harness (T3 provider) | Models | Delegate with |
|---|---|---|---|
| Anthropic | Claude Code (`claudeAgent`) | `claude-opus-5-5`, `claude-sonnet-5-5`, `claude-haiku-5-5` | the native sub-agent tool (`Agent`) with `model` and `effort`; otherwise T3 `delegate_task` with provider `claudeAgent` |
| Antigravity | Antigravity (`antigravity`) | `gemini-4-neon`, `gemini-4-hydrogen` | the native sub-agent tool with model and `thought_level`; otherwise T3 `delegate_task` with provider `antigravity` |
| OpenCode | OpenCode (`opencode`) | the `openrouter/...` and `opencode/...` IDs in section 3 | the native sub-agent tool with model and `variant`; otherwise T3 `delegate_task` with provider `opencode` |
| OpenCode (free) | OpenCode (`opencode`) | the `openrouter/...:free` and `opencode/...-free` IDs in section 3 | the native sub-agent tool with model and `variant`; otherwise T3 `delegate_task` with provider `opencode` |

Identify your pool from your own model ID and harness. Stop and report `unsupported session model: <id> in <harness>` when:

- a Claude model runs inside Antigravity;
- the session runs an Orchestrator mode (planner + executor in one session);
- the model ID is not in the table above, or the harness is unclear.

Never call a tool that targets another provider. A user request for a model from another pool is refused: say it is outside the `<pool>` pool and stop. The user switches the session's harness.

## 2. Pick the tier

Tier = the higher of the task tier and the domain floor.

| Tier | Task |
|---|---|
| T0 | Design, architecture, spec and proposal writing, code review, decision records |
| T1 | Hardest bugs, bespoke UI, motion and 3D, work that failed elsewhere |
| T2 | Strict logic, specs-to-tests, work that must be right on the first pass |
| T3 | Everyday features across a few files |
| T4 | Large repo-wide refactors and migrations: one planner, several editors |
| T5 | Scoped CRUD, writing unit tests, mechanical edits, small UI tweaks |
| T6 | Light text: docs, comments, changelogs, commit messages |
| T7 | Bulk reading and summarizing: large logs, dumps, whole repositories |

| Domain | Floor |
|---|---|
| Security, auth, crypto, payments and money | T1 |
| Bespoke frontend UI, motion, 3D | T1 |
| Database migrations and schema changes | T2 |
| Data engineering pipelines that write or delete data | T2 |
| ML training and evaluation code | T2 |
| MLOps: serving, model registry, drift monitoring | T2 |
| DevOps and CI touching production; infrastructure as code; cloud changes | T2 |
| Concurrency, embedded and systems code | T2 |
| Agent and LLM application logic | T2 |
| Web backend and frontend features, mobile, game development | T3 |
| Data analysis and BI queries, dashboards, data visualization | T3 |
| Data science notebooks and analysis | T3 |
| QA and test writing; docs and technical writing | none |

Spec writing is T0 whatever the domain.

## 3. Pick the model

Brackets hold the value of the model's own option: `effort` (Anthropic), `thought_level` (Antigravity), `variant` (OpenCode). `openrouter/recursive/flint-v1.1:free` has no option.

| Tier | Anthropic | Antigravity | OpenCode | OpenCode (free) |
|---|---|---|---|---|
| T0 | `claude-opus-5-5` [high] | `gemini-4-neon` [high] | `openrouter/deepseek/deepseek-v4.1-flash-1017` [high] | `opencode/deepseek-v4.1-flash-free` [high] |
| T1 | `claude-opus-5-5` [high] | `gemini-4-neon` [high] | `openrouter/deepseek/deepseek-v4.1-flash-1017` [max] | `opencode/deepseek-v4.1-flash-free` [max] |
| T2 | `claude-opus-5-5` [medium] | `gemini-4-neon` [high] | `openrouter/deepseek/deepseek-v4.1-flash-1017` [high] | `opencode/deepseek-v4.1-flash-free` [high] |
| T3 | `claude-sonnet-5-5` [medium] | `gemini-4-neon` [medium] | `openrouter/deepseek/deepseek-v4.1-flash-1017` [low] | `opencode/nemotron-3.5-super-vl-free` [medium] |
| T4 | plan `claude-opus-5-5` [high], edit `claude-sonnet-5-5` [medium] | plan `gemini-4-neon` [high], edit `gemini-4-hydrogen` [medium] | plan `openrouter/deepseek/deepseek-v4.1-flash-1017` [high], edit `openrouter/z-ai/glm-5.3-flash` [low] | plan `opencode/deepseek-v4.1-flash-free` [high], edit `opencode/nemotron-3.5-super-vl-free` [low] |
| T5 | `claude-haiku-5-5` [low] | `gemini-4-hydrogen` [medium] | `openrouter/z-ai/glm-5.3-flash` [low] | `openrouter/recursive/flint-v1.1:free` |
| T6 | `claude-haiku-5-5` [low] | `gemini-4-hydrogen` [low] | `openrouter/nvidia/nemotron-3.5-super-vl:free` [none], paid fallback `openrouter/z-ai/glm-5.3-flash` [low] | `openrouter/nvidia/nemotron-3.5-super-vl:free` [none] |
| T7 | `claude-sonnet-5-5` [low] | `gemini-4-hydrogen` [low] | `opencode/subq-savant-1.4-free` [low], paid fallback `openrouter/z-ai/glm-5.3-flash` [low] | `opencode/subq-savant-1.4-free` [low] |

Never use Claude's `ultrathink` or `ultracode` options. On OpenCode, use `none` only on T6.

## 4. Escalate effort

When a sub-agent's output fails review or tests, rerun it on the same model one effort level higher. Never switch to another model to escalate.

| Effort scale | Levels, low to high |
|---|---|
| Anthropic | `low`, `medium`, `high`, `xhigh`, `max` |
| Antigravity | `low`, `medium`, `high`, `xhigh` |
| OpenCode | the model's own `variant` values, in the order T3 lists them |
| OpenCode (free) | as OpenCode (`openrouter/recursive/flint-v1.1:free` has none) |

The top level (`max`, `xhigh`, or the model's last variant) is used only for security fixes and data-loss bugs. For other work the level below the top is the ceiling. Failing at the ceiling, or on `openrouter/recursive/flint-v1.1:free`, is a hard stop.

## 5. Delegate

- Delegate without asking, by the tables above. Keep a task inline only when it is a single quick command or read.
- Depth is two levels at most: session, child, grandchild. A grandchild never spawns sub-agents.
- A child spawns only at its own tier or a lower one, in the same pool. A T4 planner may spawn T5 editors; a T5 child never spawns a T0 model.
- Every brief names the tier, model, effort, depth and pool, and repeats: stay in the `<pool>` pool, read `.agents/skills/model-routing/SKILL.md`, and stop on any limit.
- A free variant (`:free`, `-free`) the user names explicitly is allowed only in the OpenCode and OpenCode (free) pools.

## 6. Hard stop

Stop the whole flow when any of these happens to a routed model:

1. A rate limit (HTTP 429).
2. An exhausted quota or credit balance.
3. The model is unavailable or deprecated.
4. The input exceeds the model's context window.
5. The requested effort level is not supported.
6. The sub-agent fails at the effort ceiling of section 4.

The only fallback: a free model whose row in section 3 names a paid fallback switches to that model once. The OpenCode (free) pool has no fallback. Every other limit stops the flow. Do not retry on another model, do not continue the task inline, do not cross pools.

Report, then wait for the user:

```
STOP: <task> | <pool> / <model> [<effort>] | <limit> | done: <what is finished> | left: <what remains>
```
