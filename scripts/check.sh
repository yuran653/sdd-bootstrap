#!/bin/sh
# Verifies a bootstrapped repository.
# Fails (exit 1) if any {{PLACEHOLDER}} is still unfilled or if scripts/sdd-check.sh fails.
# Lists every [TODO-CLARIFY] so it can be reported; these do not fail the check.
# The literal "[TODO-CLARIFY: <question>]" is the convention's own description
# in AGENTS.md, not an open item, so it is filtered out.
# Usage: sh check.sh [target-dir]   (default: current directory)

set -eu

target=${1:-.}
cd "$target"

paths=""
for p in AGENTS.md CLAUDE.md docs specs .github/workflows/sdd-check.yml; do
    [ -e "$p" ] && paths="$paths $p"
done

if [ -z "$paths" ]; then
    echo "error: no bootstrapped files found in $target" >&2
    exit 1
fi

# shellcheck disable=SC2086
unfilled=$(grep -rn '{{[A-Z_]*}}' $paths || true)
# shellcheck disable=SC2086
todos=$(grep -rn 'TODO-CLARIFY' $paths | grep -v 'TODO-CLARIFY: <question>' || true)

if [ -n "$todos" ]; then
    echo "Open TODO-CLARIFY items:"
    echo "$todos"
else
    echo "Open TODO-CLARIFY items: none"
fi

if [ -n "$unfilled" ]; then
    echo "Unfilled placeholders:"
    echo "$unfilled"
    exit 1
fi

echo "Unfilled placeholders: none"

# Every command in AGENTS.md must also run in CI, so the two lists cannot drift apart.
wf=.github/workflows/sdd-check.yml
if [ -f AGENTS.md ] && [ -f "$wf" ]; then
    cmds=$(sed -nE 's/^- (Build|Lint|Type-check|Test): `(.*)`$/\2/p' AGENTS.md)
    missing=""
    while IFS= read -r cmd; do
        [ -n "$cmd" ] || continue
        grep -qF -- "$cmd" "$wf" || missing="$missing
  $cmd"
    done <<EOF
$cmds
EOF
    if [ -n "$missing" ]; then
        echo "Commands in AGENTS.md missing from $wf:$missing"
        exit 1
    fi
    echo "AGENTS.md commands present in CI: yes"
fi

if [ -f scripts/sdd-check.sh ]; then
    sh scripts/sdd-check.sh
else
    echo "error: scripts/sdd-check.sh is missing" >&2
    exit 1
fi
