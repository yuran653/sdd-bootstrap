# Blueprint

Why this version looks the way it does. It replaced 0.9 (tag `v0.9`) in December 2026. How to use it is in the README and the skills.

## Decisions

| Decision | Reason |
|---|---|
| Rewrite instead of an upgrade | 0.9 had grown to about 139 KB; most of it checked itself |
| The spec is edited in place on the change's branch | Separate "pending" files were not found by search and had to be merged by hand. The branch is the pending state, and the diff is what the user approves |
| One file per change | Four files and an archive folder per change were mostly headings |
| The implementer runs tests but cannot change them | Without running them it cannot know that it is done. `check.py lock` stores a fingerprint of the tests, so an edit shows |
| Another model family reviews | A model tends to miss its own kind of mistake |
| The agent names the work, a script names the model | The same work, files and quota always give the same model |
| The sub-agent prints its own brief | Retelling lost requirements, and copying costs tokens twice |
| Two failures stop the flow | The second model is stronger. If it fails too, the spec is the likelier problem |
| Wrong code is shown in decisions | Text says what to avoid; code shows what it looks like when it seems right |
| Hashes only in decisions, plus a `Change:` line in commits | A commit cannot contain its own hash. The line is found by `git log --grep` |
| `CLAUDE.md` and `GEMINI.md` hold one line, `@AGENTS.md` | Tested on 2026-12-23: Claude Code, Antigravity and OpenCode each load the rules once |

## Models

Chosen on 2026-12-23. The score is the Artificial Analysis coding agent index, read through OpenRouter.

| Model | Score | Used for |
|---|---|---|
| Opus 5.6 | 60 | Main thread, sensitive code |
| Gemini Neon | 59 | Complex code, review of Claude's code |
| Sonnet 5.6 | 57 | Review of full changes, backup for tests |
| Sonnet 5.5 in Antigravity | 56 | Tests and light reviews. It has its own small quota, separate from Claude's and Gemini's |
| Gemini Helium | 50 | Code of full changes |
| DeepSeek V4.1 Flash 1214 | 49 | The light workhorse: code of light changes, mechanical work |

A model is passed over when less than 15% of its quota is left. The first `agy usage` call after a pause renews a login and can lose its connection, so usage is read up to three times and then remembered for ten minutes. OpenCode has no quota to read; its key has a weekly limit.

## Left out on purpose

Module dependency checks, size limits, spec compaction, a GitLab template, branch protection, validation of the model table. Add one when a real project misses it.
