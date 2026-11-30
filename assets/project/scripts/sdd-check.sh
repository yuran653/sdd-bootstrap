#!/bin/sh
# Stack-agnostic SDD integrity check for bootstrapped repositories.
# Checks:
#   1. Every [verified] criterion ID (R-<cap>-NN.x) in specs/*/spec.md is referenced in non-spec files (tests).
#   2. Every [untested: ...] or [drift: ...] criterion includes a non-empty reason.
#   3. Surfaces all active [drift: ...] and [untested: ...] items; --strict fails on unresolved [drift].
#   4. No duplicate requirement or criterion IDs across specs/*/spec.md.
#   5. specs/INDEX.md lists every specs/<cap>/spec.md; docs/decisions/INDEX.md lists every ADR-*.md.
#   6. No open [TODO-CLARIFY] items remain in specs/.
#   7. AGENTS.md stays thin (warns > 80 lines; --strict fails > 120 lines).
#   8. With --strict: fails if any unarchived change folder exists under changes/ (excluding archive/).
# Usage: sh scripts/sdd-check.sh [--strict]

set -eu

strict=0
if [ "${1:-}" = "--strict" ]; then
    strict=1
fi

fail=0

err() {
    echo "FAIL: $1" >&2
    fail=1
}

# 1–6: Check specs/*/spec.md
spec_files=$(find specs -mindepth 2 -maxdepth 2 -name 'spec.md' 2>/dev/null | sort || true)

if [ -n "$spec_files" ]; then
    # Check for open TODO-CLARIFY in specs/
    spec_todos=$(grep -rn 'TODO-CLARIFY' specs/ 2>/dev/null | grep -v 'TODO-CLARIFY: <question>' || true)
    if [ -n "$spec_todos" ]; then
        err "Open TODO-CLARIFY items in specs/:"
        echo "$spec_todos" >&2
    fi

    # Check duplicate criterion IDs
    all_ids=$(grep -rhoE 'R-[A-Za-z0-9_-]+-[0-9]+(\.[a-z]+)?' $spec_files 2>/dev/null | sort || true)
    dup_ids=$(printf '%s\n' "$all_ids" | uniq -d || true)
    if [ -n "$dup_ids" ]; then
        err "Duplicate requirement/criterion IDs in specs/:"
        echo "$dup_ids" >&2
    fi

    # Check [untested] or [drift] without a reason
    bad_status=$(grep -rnE '\[(untested|drift)\s*:?\s*\]' $spec_files 2>/dev/null || true)
    if [ -n "$bad_status" ]; then
        err "Criteria marked [untested] or [drift] without a reason:"
        echo "$bad_status" >&2
    fi

    # Surface active [drift: ...] and [untested: ...] items
    drift_items=$(grep -rnE '\[drift:[^]]+\]' $spec_files 2>/dev/null || true)
    if [ -n "$drift_items" ]; then
        if [ "$strict" -eq 1 ]; then
            err "Unresolved [drift] criteria in specs/:"
            echo "$drift_items" >&2
        else
            echo "INFO: Active [drift] criteria in specs/:"
            echo "$drift_items"
        fi
    fi

    untested_items=$(grep -rnE '\[untested:[^]]+\]' $spec_files 2>/dev/null || true)
    if [ -n "$untested_items" ]; then
        echo "INFO: Active [untested] criteria in specs/:"
        echo "$untested_items"
    fi

    # Check every [verified] criterion ID appears outside specs/, docs/, and changes/
    verified_ids=$(grep -hE '^\- \*\*R-[A-Za-z0-9_-]+-[0-9]+\.[a-z]+\*\* \[verified\]' $spec_files 2>/dev/null \
        | sed -E 's/^\- \*\*(R-[A-Za-z0-9_-]+-[0-9]+\.[a-z]+)\*\*.*/\1/' | sort -u || true)

    for cid in $verified_ids; do
        found=$(grep -rl --exclude-dir=.git --exclude-dir=specs --exclude-dir=docs --exclude-dir=changes --exclude-dir=.agents "$cid" . 2>/dev/null || true)
        if [ -z "$found" ]; then
            err "Verified criterion $cid is not referenced in any test/source file"
        fi
    done

    # Check specs/INDEX.md lists every capability spec
    if [ -f specs/INDEX.md ]; then
        for sf in $spec_files; do
            cap=$(basename "$(dirname "$sf")")
            if ! grep -q "$cap" specs/INDEX.md; then
                err "Capability '$cap' ($sf) is missing from specs/INDEX.md"
            fi
        done
    else
        err "specs/INDEX.md is missing"
    fi
fi

# Check docs/decisions/INDEX.md lists every ADR-*.md
adr_files=$(find docs/decisions -maxdepth 1 -name 'ADR-*.md' 2>/dev/null | sort || true)
if [ -n "$adr_files" ]; then
    if [ -f docs/decisions/INDEX.md ]; then
        for af in $adr_files; do
            adr_name=$(basename "$af")
            if ! grep -q "$adr_name" docs/decisions/INDEX.md; then
                err "Decision record '$adr_name' is missing from docs/decisions/INDEX.md"
            fi
        done
    else
        err "docs/decisions/INDEX.md is missing"
    fi
fi

# 7: Check AGENTS.md size budget
if [ -f AGENTS.md ]; then
    agents_lines=$(wc -l < AGENTS.md | tr -d ' ')
    if [ "$strict" -eq 1 ] && [ "$agents_lines" -gt 120 ]; then
        err "AGENTS.md is $agents_lines lines (strict limit: 120). Move detail to skills or docs/."
    elif [ "$agents_lines" -gt 80 ]; then
        echo "WARN: AGENTS.md is $agents_lines lines (recommended <= 80). Keep always-loaded context thin."
    fi
fi

# 8: Check unarchived changes
open_changes=$(find changes -mindepth 1 -maxdepth 1 -type d ! -name 'archive' 2>/dev/null | sort || true)
if [ -n "$open_changes" ]; then
    if [ "$strict" -eq 1 ]; then
        err "Unarchived change folders found in changes/:"
        echo "$open_changes" >&2
    else
        echo "INFO: Open change folders in changes/:"
        echo "$open_changes"
    fi
fi

if [ "$fail" -ne 0 ]; then
    exit 1
fi

echo "OK: SDD integrity checks passed."
