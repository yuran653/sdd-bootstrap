#!/bin/sh
# Installs or updates the sdd and model-routing skills in a project.
# Usage: sh install.sh [--ci] <project-dir>     (--ci adds a GitHub workflow)
# Replaces only its own two skill folders; every other file that exists stays as it is.
set -eu

src=$(cd "$(dirname "$0")" && pwd -P)
ci=0
[ "${1:-}" = "--ci" ] && { ci=1; shift; }
[ $# -eq 1 ] && [ -d "$1" ] || { sed -n '3,4s/^# //p' "$0" >&2; exit 2; }
cd "$1"

stop() { echo "$1" >&2; exit 1; }
command -v python3 >/dev/null || stop "python3 is needed."
[ "$(git rev-parse --show-toplevel 2>/dev/null)" = "$(pwd -P)" ] || stop "$1 is not the root of a git repository."
[ ! -e .agents/skills/sdd-change ] || stop "This project uses the old SDD (0.9). Follow \"Move a project from the old version\" in README.md."
[ -z "$(git status --porcelain -- .agents/skills/sdd .agents/skills/model-routing)" ] ||
    stop "The installed skills have uncommitted changes. Commit or drop them first."

mkdir -p .agents/skills .claude/skills
for skill in sdd model-routing; do
    rm -rf ".agents/skills/$skill"
    cp -R "$src/skills/$skill" ".agents/skills/$skill"
    if [ ! -e ".claude/skills/$skill" ]; then
        ln -sfn "../../.agents/skills/$skill" ".claude/skills/$skill"
    fi
done
git -C "$src" describe --always --tags 2>/dev/null > .agents/skills/sdd/VERSION || echo unknown > .agents/skills/sdd/VERSION

if [ ! -e AGENTS.md ]; then
    cp "$src/templates/AGENTS.md" AGENTS.md
elif ! grep -q '^- Sensitive paths:' AGENTS.md; then
    cp "$src/templates/AGENTS.md" AGENTS.sdd.md
    echo "AGENTS.md exists: merge AGENTS.sdd.md into it, then delete AGENTS.sdd.md."
fi
for f in CLAUDE.md GEMINI.md; do
    if [ ! -e "$f" ]; then
        rm -f "$f" # a link that leads nowhere
        echo '@AGENTS.md' > "$f"
    elif [ ! "$f" -ef AGENTS.md ] && [ "$(cat "$f")" != "@AGENTS.md" ]; then
        echo "$f has its own text: move its rules to AGENTS.md, then leave only the line @AGENTS.md."
    fi
done
if [ "$ci" -eq 1 ] && [ ! -e .github/workflows/sdd.yml ]; then
    mkdir -p .github/workflows
    cp "$src/templates/sdd.yml" .github/workflows/sdd.yml
fi
python3 .agents/skills/sdd/scripts/check.py index
echo "Installed $(cat .agents/skills/sdd/VERSION). Next: fill in every TODO: in AGENTS.md."
