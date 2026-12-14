#!/bin/sh
# Copies assets/project/ and one CI template (assets/ci/<ci>/) into a target directory,
# preserving paths, then fills {{PLACEHOLDERS}} in the files it created.
#
# An empty repository needs only PROJECT_NAME and PROJECT_PURPOSE. A command or stack that is not
# given reads "not set" in AGENTS.md and is left out of the CI file, so CI passes from day one.
# A target outside any git repository gets `git init -b main`; nothing is ever committed.
#
# Existing files are never overwritten; they are reported as skipped. Three existing files get
# an idempotent append instead, so agents actually load the SDD workflow:
#   AGENTS.md  - the template's <!-- sdd:begin --> ... <!-- sdd:end --> block, if absent.
#   CLAUDE.md  - an "@AGENTS.md" import line, if it does not import AGENTS.md yet.
#   GEMINI.md  - the same import line, on the same condition.
# Copied scripts/*.sh files are marked executable.
#
# Options:
#   --dry-run            report what would happen, change nothing
#   --ci github|gitlab|none   CI template to add (default: github)
#   --refresh            for a repository bootstrapped earlier: also replace the files this skill
#                        owns (its scripts and skills, the SDD block in AGENTS.md) and print how the
#                        CI file differs from the template. Needs a clean git work tree.
#   --set KEY=VALUE      fill {{KEY}} in created files; an empty VALUE deletes every line that
#                        holds {{KEY}} (a command the project does not have). Repeatable.
# Usage: sh bootstrap.sh [--dry-run] [--refresh] [--ci <ci>] [--set KEY=VALUE]... [target-dir]

set -eu

dry_run=0
refresh=0
ci=github
script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
sets=$(mktemp)
list=$(mktemp)
made=$(mktemp)
scratch=$(mktemp)
trap 'rm -f "$sets" "$list" "$made" "$scratch"' EXIT

while [ $# -gt 0 ]; do
    case "$1" in
        --dry-run) dry_run=1; shift ;;
        --refresh) refresh=1; shift ;;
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

if [ "$refresh" -eq 1 ]; then
    dirty=$(git -C "$target" status --porcelain 2>/dev/null) \
        || { echo "error: --refresh needs a git repository, so every replaced file can be recovered" >&2; exit 1; }
    if [ -n "$dirty" ] && [ "$dry_run" -eq 0 ]; then
        echo "error: --refresh needs a clean work tree. Commit or stash first:" >&2
        echo "$dirty" >&2
        exit 1
    fi
fi

if ! git -C "$target" rev-parse --git-dir >/dev/null 2>&1; then
    if ! command -v git >/dev/null 2>&1; then
        echo "warning: git not found; run 'git init' yourself" >&2
    elif [ "$dry_run" -eq 1 ]; then
        echo "would run     git init -b main"
    else
        git init -q -b main "$target"
        echo "git init (branch main, nothing committed)"
    fi
fi

created=0
skipped=0
appended=0
updated=0

# owned <rel>: files this skill maintains and --refresh may replace.
owned() {
    case "$1" in
        scripts/sdd-check.sh|scripts/protect-branch.sh) ;;
        .agents/skills/sdd-change/*|.agents/skills/model-routing/*|.agents/skills/compact-spec/*) ;;
        .claude/skills/compact-spec/*) ;;
        *) return 1 ;;
    esac
}

# replace <rel> <file with the new content>: writes through, keeping mode and symlinks.
replace() {
    if cmp -s "$2" "$target/$1"; then
        skipped=$((skipped + 1))
        return 0
    fi
    if [ "$dry_run" -eq 1 ]; then echo "would update  $1"; else cat "$2" > "$target/$1"; echo "updated  $1"; fi
    updated=$((updated + 1))
}

# fill <file>: replaces {{KEY}} by its --set value; a line holding a key with an empty value goes.
fill() {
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
        }' "$1" | case "$1" in
            */AGENTS.md) sed -e 's/`{{CMD_[A-Z_]*}}`/not set/' -e 's/{{STACK}}/not set/' ;;
            *) sed -e 's/{{CI_IMAGE}}/alpine:3.20/' -e 's/{{CMD_TEST_ONE}}//' -e '/{{CMD_[A-Z_]*}}/d' ;;
        esac
}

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
        if [ "$refresh" -eq 1 ] && owned "$rel"; then
            replace "$rel" "$from/$rel"
        elif [ "$refresh" -eq 1 ] && [ "$rel" = "AGENTS.md" ] && grep -q '<!-- sdd:begin' "$dest"; then
            grep -q '<!-- sdd:end -->' "$dest" || { echo "error: AGENTS.md has sdd:begin but no sdd:end marker" >&2; exit 1; }
            awk -v src="$src/AGENTS.md" '
                /<!-- sdd:begin/ {
                    while ((getline l < src) > 0) { if (l ~ /<!-- sdd:begin/) on = 1; if (on) print l; if (l ~ /<!-- sdd:end -->/) on = 0 }
                    cut = 1
                }
                !cut
                /<!-- sdd:end -->/ { cut = 0 }' "$dest" > "$scratch"
            replace "$rel" "$scratch"
        elif [ "$refresh" -eq 1 ] && { [ "$rel" = ".gitlab-ci.yml" ] || [ "$rel" = ".github/workflows/sdd-check.yml" ]; }; then
            echo "kept     $rel; changes the template would make (apply by hand):"
            fill "$from/$rel" | diff -u "$dest" - | sed 's/^/    /' || true
            skipped=$((skipped + 1))
        elif [ "$rel" = "AGENTS.md" ] && ! grep -q 'sdd:begin' "$dest"; then
            append "$rel" "$(sed -n '/<!-- sdd:begin/,/<!-- sdd:end -->/p' "$src/AGENTS.md")" "SDD block"
        elif { [ "$rel" = "CLAUDE.md" ] || [ "$rel" = "GEMINI.md" ]; } && [ ! "$dest" -ef "$target/AGENTS.md" ] \
            && ! grep -qE '(^|[[:space:]])@(\./)?AGENTS\.md' "$dest"; then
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
while IFS= read -r f; do
    grep -q '{{' "$f" || continue
    fill "$f" > "$scratch"
    cat "$scratch" > "$f"
done < "$made"

if [ "$dry_run" -eq 1 ]; then
    echo "dry-run: $created would be created, $appended would be appended, $updated would be updated, $skipped would be skipped"
else
    echo "done: $created created, $appended appended, $updated updated, $skipped skipped"
fi
