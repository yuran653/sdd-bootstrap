#!/bin/sh
# Copies assets/project/ into a target directory, preserving paths.
# Existing files are never overwritten; they are reported as skipped.
# If AGENTS.md already exists, writes AGENTS.sdd-snippet.md (or notes it in --dry-run)
# to simplify brownfield merging.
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
agents_existed=0

# The file list goes through a temp file so the loop runs in this shell
# and the counters survive it.
list=$(mktemp)
trap 'rm -f "$list"' EXIT
(cd "$src" && find . -type f | sort) > "$list"

while IFS= read -r rel; do
    rel=${rel#./}
    dest="$target/$rel"
    if [ -e "$dest" ]; then
        if [ "$rel" = "AGENTS.md" ]; then
            agents_existed=1
        fi
        if [ "$dry_run" -eq 1 ]; then
            echo "would skip    $rel"
        else
            echo "skipped  $rel"
        fi
        skipped=$((skipped + 1))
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

if [ "$agents_existed" -eq 1 ]; then
    snippet="$target/AGENTS.sdd-snippet.md"
    if [ "$dry_run" -eq 1 ]; then
        echo "would create  AGENTS.sdd-snippet.md (merge into existing AGENTS.md, then delete)"
    else
        cp "$src/AGENTS.md" "$snippet"
        echo "created  AGENTS.sdd-snippet.md (merge SDD sections into existing AGENTS.md, then delete)"
    fi
fi

if [ "$dry_run" -eq 1 ]; then
    echo "dry-run: $created would be created, $skipped would be skipped"
else
    echo "done: $created created, $skipped skipped"
fi
