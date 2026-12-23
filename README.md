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

## Move a project from the old version

For a project that has `.agents/skills/sdd-change` (version 0.9 and older). Give your agent this prompt in the project's root folder:

```
Move this project to the new SDD, and make its specs describe what the project really does today.
Change no product code: a bug you find is reported, not fixed.

1. Read all of it first: specs, open and archived changes, decisions, docs/constitution.md,
   docs/architecture.md, AGENTS.md, CI, the code and the tests. Stop if a change is still open.
   Tell me about branches that are not merged.
2. Create the branch change/move-to-new-sdd. Delete the old SDD: .agents/skills/{sdd-change,
   compact-spec,model-routing,sdd-bootstrap}, .claude/skills/compact-spec, scripts/sdd-check.sh,
   scripts/protect-branch.sh, and its CI steps. Keep every CI step that checks the project itself.
3. Run `sh ~/projects/sdd-bootstrap/install.sh --ci .` and fill in AGENTS.md. Rules of the
   constitution, the architecture and the old AGENTS.md that still apply go there, in short form.
   Then delete those documents. Prove that the test command really runs every test.
4. Compare every requirement with the code and the tests, whatever its old status says. Move each
   specs/<name>/spec.md to specs/<name>.md in the new format: correct it in place, merge duplicates,
   delete what is gone, add important behavior that no requirement mentions. IDs stay the same.
   [verified] only with a test that proves the sentence. Otherwise [untested: reason], and
   [untested: known bug, ...] where the code breaks a rule that is still wanted.
5. Each archived change becomes one short changes/<name>.md: Summary, Date, "Size: imported", what
   changed and why, what was rejected, and the commit that holds the originals. Each decision about
   an approach to avoid gets the new format, with the old code from git where it helps.
6. `check.py new change move-to-new-sdd`, Size: full. "Before and after" names every requirement
   and what you corrected. "Design" lists the bugs you found and how sure you are of each.
7. Show me the specs, the bugs, and every place where you could not tell whether the spec or the
   code is right. After my yes: commit, review with `route.py review --change move-to-new-sdd
   --author <your model family>`, fix, run check.py, and open the pull request.
```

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
