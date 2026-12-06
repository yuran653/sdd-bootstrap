#!/bin/sh
# Copies assets/project/ and one CI template (assets/ci/<ci>/) into a target directory,
# preserving paths, then fills {{PLACEHOLDERS}} in the files it created.
#
# Existing files are never overwritten; they are reported as skipped. Three existing files get
# an idempotent append instead, so agents actually load the SDD workflow:
#   AGENTS.md  - the template's <!-- sdd:begin --> ... <!-- sdd:end --> block, if absent.
#   CLAUDE.md  - an "@AGENTS.md" import line, if it does not mention AGENTS.md.
#   GEMINI.md  - the same import line, on the same condition.
# Copied scripts/*.sh files are marked executable.
#
# Options:
#   --dry-run            report what would happen, change nothing
#   --ci github|gitlab|none   CI template to add (default: github)
#   --set KEY=VALUE      fill {{KEY}} in created files; an empty VALUE deletes every line that
#                        holds {{KEY}} (a command the project does not have). Repeatable.
# Usage: sh bootstrap.sh [--dry-run] [--ci <ci>] [--set KEY=VALUE]... [target-dir]

set -eu

dry_run=0
ci=github
script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
sets=$(mktemp)
list=$(mktemp)
made=$(mktemp)
trap 'rm -f "$sets" "$list" "$made"' EXIT

while [ $# -gt 0 ]; do
    case "$1" in
        --dry-run) dry_run=1; shift ;;
        --ci) ci="${2:?--ci needs github, gitlab or none}"; shift 2 ;;
        --set)
            kv="${2:?--set needs KEY=VALUE}"
            case "$kv" in *=*) ;; *) echo "error: --set needs KEY=VALUE, got '$kv'" >&2; exit 2 ;; esac
            key=${kv%%=*}
            case "$key" in *[!A-Z0-9_]*|'') echo "error: placeholder keys are A-Z, 0-9 and _: '$key'" >&2; exit 2 ;; esac
            printf '%s\t%s\n' "$key" "${kv#*=}" >> "$sets"
            shift 2 ;;
        -*) echo "error: unknown option $1" >&2; exit 2 ;;
        *) break ;;
    esac
done

target=${1:-.}
src="$script_dir/../assets/project"
case "$ci" in
    github|gitlab) ci_src="$script_dir/../assets/ci/$ci" ;;
    none) ci_src="" ;;
    *) echo "error: --ci must be github, gitlab or none" >&2; exit 2 ;;
esac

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

# "<source dir><TAB><relative path>" for every template file. A temp file keeps the loop in
# this shell so the counters survive it.
(cd "$src" && find . -type f | sort | sed "s#^\./#$src	#") > "$list"
[ -z "$ci_src" ] || (cd "$ci_src" && find . -type f | sort | sed "s#^\./#$ci_src	#") >> "$list"

while IFS="	" read -r from rel; do
    dest="$target/$rel"
    if [ -e "$dest" ]; then
        if [ "$rel" = "AGENTS.md" ] && ! grep -q 'sdd:begin' "$dest"; then
            append "$rel" "$(sed -n '/<!-- sdd:begin/,/<!-- sdd:end -->/p' "$src/AGENTS.md")" "SDD block"
        elif { [ "$rel" = "CLAUDE.md" ] || [ "$rel" = "GEMINI.md" ]; } && ! grep -q 'AGENTS\.md' "$dest"; then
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
            cp "$from/$rel" "$dest"
            case "$rel" in
                scripts/*.sh) chmod +x "$dest" ;;
            esac
            echo "created  $rel"
            echo "$dest" >> "$made"
        fi
        created=$((created + 1))
    fi
done < "$list"

# Fill placeholders in the files this run created; user files are never touched.
if [ -s "$sets" ] && [ "$dry_run" -eq 0 ]; then
    while IFS= read -r f; do
        grep -q '{{' "$f" || continue
        tmp="$f.sdd-tmp"
        awk -v sets="$sets" '
            BEGIN {
                while ((getline l < sets) > 0) {
                    i = index(l, "\t"); n++
                    key[n] = "{{" substr(l, 1, i - 1) "}}"; val[n] = substr(l, i + 1)
                }
            }
            {
                line = $0
                for (j = 1; j <= n; j++) {
                    if (index(line, key[j]) == 0) continue
                    if (val[j] == "") next
                    out = ""; rest = line
                    while ((p = index(rest, key[j])) > 0) {
                        out = out substr(rest, 1, p - 1) val[j]; rest = substr(rest, p + length(key[j]))
                    }
                    line = out rest
                }
                print line
            }' "$f" > "$tmp"
        cat "$tmp" > "$f" && rm -f "$tmp"
    done < "$made"
fi

if [ "$dry_run" -eq 1 ]; then
    echo "dry-run: $created would be created, $appended would be appended, $skipped would be skipped"
else
    echo "done: $created created, $appended appended, $skipped skipped"
fi
