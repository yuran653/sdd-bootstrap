#!/bin/sh
# Picks the model family with more subscription quota left, for .agents/skills/model-routing/SKILL.md.
# Families: claude (own subscription), gemini and agy-claude (Antigravity's "Gemini Models" and
# "Claude and GPT models" groups). A family's score is the lowest percentage left over its 5-hour and weekly limits. The higher score
# wins, a tie goes in the order claude, gemini, agy-claude, and a family below SDD_QUOTA_MIN (default 15) or unreadable is never picked.
# Usage: sh quota.sh [claude|gemini|agy-claude]...   (default: all three; tier 1 passes "claude gemini" because Opus is not used through Antigravity)
# Last line: "use: <family>" (exit 0), "stop: ..." (exit 3: every readable family is
# too low), "ask: ..." (exit 4: no family could be read).

set -eu

min=${SDD_QUOTA_MIN:-15}
[ $# -gt 0 ] || set -- claude gemini agy-claude
# Neither command needs the repository; running elsewhere keeps its hooks and settings out.
cd "${TMPDIR:-/tmp}"

# Each prints "<percent left><TAB><reset time>" per limit window.
# shortcut: `claude -p /usage` has no JSON form, so its text is parsed; switch when it gets one.
claude_windows() {
    claude -p "/usage" </dev/null 2>/dev/null \
        | sed -nE 's/^Current (session|week)[^:]*: *([0-9]+)(\.[0-9]+)?% used(.*resets (.*))?$/\2	\5/p' \
        | awk -F'\t' '{ print 100 - $1 "\t" $2 }'
}
# agy usage rows: group, window name, "NN%", reset time.
agy_windows() {
    agy usage </dev/null 2>/dev/null \
        | awk -F'\t' -v g="$1" '$1 == g && $3 ~ /^[0-9.]+%$/ { print int($3) "\t" $4 }'
}
gemini_windows() { agy_windows "Gemini Models"; }
agy_claude_windows() { agy_windows "Claude and GPT models"; }

best="" best_left=-1 readable=0 low=""
for family in "$@"; do
    case "$family" in claude|gemini|agy-claude) ;; *) echo "usage: quota.sh [claude|gemini|agy-claude]..." >&2; exit 2 ;; esac
    windows=$("$(printf %s "$family" | tr - _)_windows" || true)
    if [ "$(printf '%s\n' "$windows" | grep -c .)" -lt 2 ]; then
        echo "$family: usage could not be read"
        continue
    fi
    readable=1
    row=$(printf '%s\n' "$windows" | sort -n | head -n 1)
    left=$(printf '%s' "$row" | cut -f1)
    reset=$(printf '%s' "$row" | cut -f2)
    echo "$family: $left% left, resets ${reset:-unknown}"
    if [ "$left" -lt "$min" ]; then
        low="$low $family ($left% left, resets ${reset:-unknown})"
    elif [ "$left" -gt "$best_left" ]; then
        # Strict ">" keeps the earlier family on a tie, which is the default argument order.
        best=$family best_left=$left
    fi
done

if [ -n "$best" ]; then
    echo "use: $best"
elif [ "$readable" -eq 1 ]; then
    echo "stop: under $min%:$low"
    exit 3
else
    echo "ask: no usage could be read"
    exit 4
fi
