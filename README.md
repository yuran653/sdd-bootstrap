# sdd-bootstrap

Spec-driven development for coding agents, for projects run from T3 Code with Claude Code, Antigravity and OpenCode.

The main thread decides, sub-agents execute, scripts enforce:

- **You discuss in the main thread.** Small fixes are done there too.
- **Sub-agents do the rest**, each with only the context it needs. The one that writes the code cannot change the tests, and a different model family reviews it.
- **The spec says what is true now.** Changing a feature changes its requirement; the old text, the reason and the failed attempts are kept elsewhere.

## Set up a project

Python 3.9 or newer and git are needed. Give your agent this prompt in the project's root folder, with the path to your copy of this repository:

```
Set up spec-driven development here.

1. Run `sh ~/projects/sdd-bootstrap/install.sh .` (add `--ci` before the dot if the project is on GitHub).
2. Fill in every TODO: in AGENTS.md from what is really in this project: read the README, the
   package files, the CI setup and the folder layout. Run the test command once to prove it works.
   For "Sensitive paths", list what handles sign-in, secrets, payments, customer data and database
   migrations. Under "Project facts", write only what the code does not show.
3. If the installer left AGENTS.sdd.md, the project had its own AGENTS.md. Merge the two: keep every
   existing rule, add the new sections, show me any contradiction, then delete AGENTS.sdd.md.
4. If CLAUDE.md or GEMINI.md has its own text, move the rules that are still valid to AGENTS.md.
   Each of the two files must end up with one line: @AGENTS.md
5. Do not write specs for existing features now. A feature gets its spec the first time it changes.
6. Run `python3 .agents/skills/sdd/scripts/check.py`, fix what it reports, and show me the diff.
   Ask me about anything you could not find out. Do not commit before I agree.
```

To update a project later, run `install.sh` again. It replaces its two skill folders and leaves every other file as it is.

On GitHub, allow only "Create a merge commit" for the project. Squash and rebase change commit hashes, and decisions refer to them.

Projects on the old version (tag `v0.9`) cannot be moved over yet; the installer stops there.

## What a project gets

| Path | Holds |
|---|---|
| `AGENTS.md` | Project facts and the few rules every agent needs; `CLAUDE.md` and `GEMINI.md` import it |
| `.agents/skills/sdd/` | The change flow, templates and `check.py` |
| `.agents/skills/model-routing/` | `models.tsv`, `route.py` (picks the model) and `brief.py` (builds the sub-agent's instructions) |
| `.claude/skills/` | Links to both skills, for Claude Code |
| `specs/` | How the project works now |
| `changes/` | What changed and why, one file per change |
| `docs/decisions/` | Failed and rejected approaches, with the wrong code beside the right code |

## Use it

Describe the fix or feature. The agent sizes it, asks what it must, and shows you the spec diff. Nothing is built before you say yes to that diff.

| Command | Does |
|---|---|
| `check.py` | Everything that must be true before a merge |
| `check.py find <word>` | Searches specs, changes and decisions |
| `route.py quota` | Quota left for Claude, Gemini, and Claude models inside Antigravity |

To change a model, edit `skills/model-routing/models.tsv` here and run `install.sh` again in each project.

## Work on this repository

`python3 tests/test_sdd.py` runs the real scripts in a throwaway project. The reasons behind the design are in [docs/blueprint.md](docs/blueprint.md).
