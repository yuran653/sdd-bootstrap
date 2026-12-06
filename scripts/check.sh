#!/bin/sh
# Verifies a bootstrapped repository.
# Fails (exit 1) if any {{PLACEHOLDER}} is still unfilled or if scripts/sdd-check.sh fails.
# Lists every [TODO-CLARIFY] so it can be reported; these do not fail the check.
# The literal "[TODO-CLARIFY: <question>]" is the convention's own description
# in AGENTS.md, not an open item, so it is filtered out.
# Also scans the git history for secrets (gitleaks binary, else the pinned Docker image) so
# findings surface at bootstrap rather than on the first pull request. It reports, never fails;
# set SDD_NO_SECRET_SCAN=1 to skip it.
# Usage: sh check.sh [target-dir]   (default: current directory)

set -eu

target=${1:-.}
cd "$target"

paths=""
for p in AGENTS.md CLAUDE.md GEMINI.md docs specs .github/workflows/sdd-check.yml .gitlab-ci.yml; do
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
for wf in .github/workflows/sdd-check.yml .gitlab-ci.yml; do
[ -f AGENTS.md ] && [ -f "$wf" ] || continue
{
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
    echo "AGENTS.md commands present in $wf: yes"
}
done

# Secret pre-scan of the whole history.
if [ -z "${SDD_NO_SECRET_SCAN:-}" ] && git rev-parse --git-dir >/dev/null 2>&1; then
    report=$(mktemp)
    rc=0
    if command -v gitleaks >/dev/null 2>&1; then
        gitleaks detect --source . --redact --no-banner --report-format json --report-path "$report" >/dev/null 2>&1 || rc=$?
        scanned=1
    elif command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
        docker run --rm -v "$PWD:/repo" -v "$report:/report.json" ghcr.io/gitleaks/gitleaks:v8.18.4 \
            detect --source=/repo --redact --no-banner --report-format json --report-path /report.json >/dev/null 2>&1 || rc=$?
        scanned=1
    else
        scanned=0
    fi
    if [ "$scanned" -eq 0 ]; then
        echo "Secret scan: skipped (no gitleaks or docker). CI runs it on the first pull request."
    elif [ "$rc" -eq 1 ]; then
        n=$(grep -c '"Fingerprint"' "$report" || true)
        echo "Secret scan: $n finding(s) in git history. The CI secret-scan step will fail until each is"
        echo "rotated and its fingerprint is listed in .gitleaksignore. Fingerprints (values redacted):"
        sed -nE 's/.*"Fingerprint": *"([^"]+)".*/  \1/p' "$report"
    elif [ "$rc" -eq 0 ]; then
        echo "Secret scan: no findings in git history."
    else
        echo "Secret scan: gitleaks could not run (exit $rc). CI runs it on the first pull request."
    fi
    rm -f "$report"
fi

if [ -f scripts/sdd-check.sh ]; then
    sh scripts/sdd-check.sh
else
    echo "error: scripts/sdd-check.sh is missing" >&2
    exit 1
fi
