#!/bin/sh
# Copies assets/project/ into a target directory, preserving paths.
# Existing files are never overwritten; they are reported as skipped. Two existing files get
# an idempotent append instead, so agents actually load the SDD workflow:
#   AGENTS.md  - the template's <!-- sdd:begin --> ... <!-- sdd:end --> block, if absent.
#   CLAUDE.md  - an "@AGENTS.md" import line, if it does not mention AGENTS.md.
# Copied scripts/*.sh files are marked executable.
# Usage: sh bootstrap.sh [--dry-run] [target-dir]   (default: current directory)

set -eu

dry_run=0
if [ "${1:-}" = "--dry-run" ]; then
    dry_run=1
    shift
fi

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
src="$script_dir/../assets/project"
target=${1:-.}

if [ ! -d "$src" ]; then
    echo "error: template directory not found: $src" >&2
    exit 1
fi
if [ ! -d "$target" ]; then
    echo "error: target is not a directory: $target" >&2
    exit 1
fi

created=0
skipped=0
appended=0

# append <rel> <text> <reason>: appends text to an existing target file.
append() {
    if [ "$dry_run" -eq 1 ]; then
        echo "would append  $1 ($3)"
    else
        printf '\n%s\n' "$2" >> "$target/$1"
        echo "appended $1 ($3)"
    fi
    appended=$((appended + 1))
}

# The file list goes through a temp file so the loop runs in this shell
# and the counters survive it.
list=$(mktemp)
trap 'rm -f "$list"' EXIT
(cd "$src" && find . -type f | sort) > "$list"

while IFS= read -r rel; do
    rel=${rel#./}
    dest="$target/$rel"
    if [ -e "$dest" ]; then
        if [ "$rel" = "AGENTS.md" ] && ! grep -q 'sdd:begin' "$dest"; then
            append "$rel" "$(sed -n '/<!-- sdd:begin/,/<!-- sdd:end -->/p' "$src/AGENTS.md")" "SDD block"
        elif [ "$rel" = "CLAUDE.md" ] && ! grep -q 'AGENTS\.md' "$dest"; then
            append "$rel" "@AGENTS.md" "import AGENTS.md"
        elif [ "$dry_run" -eq 1 ]; then
            echo "would skip    $rel"
            skipped=$((skipped + 1))
        else
            echo "skipped  $rel"
            skipped=$((skipped + 1))
        fi
    else
        if [ "$dry_run" -eq 1 ]; then
            echo "would create  $rel"
        else
            mkdir -p "$(dirname -- "$dest")"
            cp "$src/$rel" "$dest"
            case "$rel" in
                scripts/*.sh) chmod +x "$dest" ;;
            esac
            echo "created  $rel"
        fi
        created=$((created + 1))
    fi
done < "$list"

if [ "$dry_run" -eq 1 ]; then
    echo "dry-run: $created would be created, $appended would be appended, $skipped would be skipped"
else
    echo "done: $created created, $appended appended, $skipped skipped"
fi
