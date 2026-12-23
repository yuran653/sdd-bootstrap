---
name: model-routing
description: Picks the model and effort for a sub-agent and builds its brief. Use before starting any sub-agent.
---

# Model routing

You name the kind of work; `route.py` picks the model from the files and the quota left. `route.py` means `python3 .agents/skills/model-routing/scripts/route.py`.

| Command | Work |
|---|---|
| `route.py tests --change <name>` | Tests for an approved change |
| `route.py code --change <name>` | Its code |
| `route.py complex --change <name>` | Code across several modules, concurrency, a hard algorithm |
| `route.py review --change <name>` | Review, always by another model family than the author |
| `route.py mechanical <file>...` | Renames, docs, looking up facts, reading long logs |

Code and mechanical work on the "Sensitive paths" of `AGENTS.md` (security, money, customer data) always goes to the strongest model.

## Start the agent

1. Commit first: an agent in its own worktree sees only commits.
2. Run the command and pass the printed JSON to `delegate_task` unchanged. The agent prints its own brief with `brief.py`, so nothing is retold or lost.
3. For `mechanical`, write the task yourself: goal, files, limits, the command that proves it is done, what to report.
4. Run one implementer at a time. Two may run only when their files do not overlap, each with `isolation: "worktree"`.
5. When it finishes, look at `git diff` before you believe the report.

Do the job in the main thread when it is smaller than its brief.

## When something goes wrong

- **The agent did not start:** repeat the command with `--skip <model>`.
- **A limit was hit during the work:** stop and tell the user what is done and what is not. Another model does not continue half-finished work by itself.
- **Exit 3:** stop and ask the user. After two failed reviews, `--again` needs their agreement.
- **A review of code that no run lists:** add `--author claude|gemini|deepseek`.

## Main thread

The user picks its model: Gemini Neon at high effort, or Sonnet 5.5 in Antigravity when Gemini's quota is low (`route.py quota`). OpenCode models work only as sub-agents.

## Changing models

`models.tsv` is the only list. After about 20 runs, compare the results and move a model that keeps failing: `grep -hE '^\| 20' changes/*.md`.
