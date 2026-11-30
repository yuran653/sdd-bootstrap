#!/bin/sh
# Stack-agnostic SDD integrity check for bootstrapped repositories.
#
# Always:
#   1. Every criterion (- **R-<cap>-NN.x**) in specs/*/spec.md has a status: [verified],
#      [untested: <reason>] or [drift: <reason>].
#   2. Every [verified] criterion is followed by `Test: <path>::<name>`; the file exists
#      (inside SDD_TEST_PATHS if set) and contains both the criterion ID and the test name.
#   3. No requirement or criterion ID is defined twice across specs/ (prose mentions are fine).
#   4. specs/INDEX.md has a row for every specs/<cap>/spec.md; docs/decisions/INDEX.md
#      lists every ADR-*.md.
#   5. No open [TODO-CLARIFY] in specs/.
#   6. Lists active [drift] and [untested] criteria, and each open change folder with its
#      Handoff "Current step".
#   7. Context budgets: AGENTS.md (warn > 80 lines), specs/INDEX.md and
#      docs/decisions/INDEX.md (warn > 100). Paths in specs/INDEX.md (Code paths) and
#      docs/architecture.md (module Path) that no longer exist.
#   8. C-05: each ADR's "Do not" line is in docs/decisions/INDEX.md, and an ADR it supersedes
#      has Status "superseded".
# --strict: budgets fail at 120 / 150 lines; missing paths fail.
# --diff <base-ref>: pull-request checks against <base-ref> (see check_diff below).
# --affected <path>...: print the capabilities whose Code paths cover the given paths, then exit.
#
# Usage: [SDD_TEST_PATHS="tests"] sh scripts/sdd-check.sh [--strict] [--diff <base-ref>]
#        sh scripts/sdd-check.sh --affected <path>...

set -eu

strict=0
base=""
tab=$(printf '\t')
fail=0

say() { # level message
    if [ "${GITHUB_ACTIONS:-}" = "true" ] && [ "$1" != "INFO" ]; then
        lvl=$(echo "$1" | tr 'A-Z' 'a-z')
        [ "$lvl" = "fail" ] && lvl=error
        [ "$lvl" = "warn" ] && lvl=warning
        echo "::$lvl::$2"
    else
        echo "$1: $2"
    fi
}
err() { say FAIL "$1" >&2; fail=1; }
warn() { say WARN "$1"; }

# table_paths <file> <column>: prints "<first column><TAB><path>" for every backticked path
# in that column of the file's markdown tables (header and separator rows skipped).
table_paths() {
    [ -f "$1" ] || return 0
    awk -F'|' -v col="$2" 'NF >= 5 {
        name = $2; gsub(/[ `]/, "", name)
        if (name == "" || name == "Capability" || name == "Module" || name ~ /^:?-+:?$/) next
        cp = $(col + 1)
        while (match(cp, /`[^`]+`/)) {
            print name "\t" substr(cp, RSTART + 1, RLENGTH - 2)
            cp = substr(cp, RSTART + RLENGTH)
        }
    }' "$1"
}
index_code_paths() { table_paths specs/INDEX.md 3; }

# Prints every capability name in the first column of specs/INDEX.md.
index_caps() {
    [ -f specs/INDEX.md ] || return 0
    awk -F'|' 'NF >= 5 {
        cap = $2; gsub(/[ `]/, "", cap)
        if (cap == "" || cap == "Capability" || cap ~ /^:?-+:?$/) next
        print cap
    }' specs/INDEX.md
}

# Prints the capabilities whose Code paths (exact, directory prefix or glob) cover any argument.
affected_caps() {
    rows=$(index_code_paths)
    [ -n "$rows" ] || return 0
    for f in "$@"; do
        printf '%s\n' "$rows" | while IFS="$tab" read -r cap cp; do
            cp=${cp%/}
            # shellcheck disable=SC2254
            case "$f" in $cp|$cp/*) echo "$cap" ;; esac
        done
    done | sort -u
}

check_line_budget() {
    file="$1"
    warn_limit="$2"
    strict_limit="$3"
    if [ -f "$file" ]; then
        lines=$(wc -l < "$file" | tr -d ' ')
        if [ "$strict" -eq 1 ] && [ "$lines" -gt "$strict_limit" ]; then
            err "$file is $lines lines (strict limit: $strict_limit). Prune or move detail out."
        elif [ "$lines" -gt "$warn_limit" ]; then
            warn "$file is $lines lines (recommended <= $warn_limit)."
        fi
    fi
}

check_specs() {
    spec_files=$(find specs -mindepth 2 -maxdepth 2 -name 'spec.md' 2>/dev/null | sort || true)
    [ -n "$spec_files" ] || return 0

    spec_todos=$(grep -rn 'TODO-CLARIFY' specs/ 2>/dev/null | grep -v 'TODO-CLARIFY: <question>' || true)
    [ -z "$spec_todos" ] || err "Open TODO-CLARIFY items in specs/:
$spec_todos"

    # shellcheck disable=SC2086
    dup_ids=$(sed -nE 's/^### (R-[A-Za-z0-9_-]+-[0-9]+):.*/\1/p; s/^- \*\*(R-[A-Za-z0-9_-]+-[0-9]+\.[a-z]+)\*\*.*/\1/p' $spec_files \
        | sort | uniq -d)
    [ -z "$dup_ids" ] || err "Requirement/criterion IDs defined more than once in specs/:
$dup_ids"

    # shellcheck disable=SC2086
    bad_status=$(grep -nE '\[(untested|drift)[[:space:]]*:?[[:space:]]*\]' $spec_files || true)
    [ -z "$bad_status" ] || err "Criteria marked [untested] or [drift] without a reason:
$bad_status"

    # One line per criterion: NOSTATUS<TAB>id, or LINK<TAB>id<TAB>test-ref (MISSING if absent).
    for sf in $spec_files; do
        rows=$(awk '
            /^- \*\*R-[A-Za-z0-9_-]+-[0-9]+\.[a-z]+\*\*/ {
                cid = $0; sub(/^- \*\*/, "", cid); sub(/\*\*.*/, "", cid)
                if ($0 ~ /^- \*\*[^*]+\*\* \[(untested|drift):[^]]+\]/) next
                if ($0 !~ /^- \*\*[^*]+\*\* \[verified\]/) { print "NOSTATUS\t" cid; next }
                tref = "MISSING"
                if ((getline nl) > 0 && nl ~ /^[[:space:]]*Test:[[:space:]]*[^[:space:]]/) {
                    tref = nl
                    sub(/^[[:space:]]*Test:[[:space:]]*`?/, "", tref)
                    sub(/`?[[:space:]]*$/, "", tref)
                }
                print "LINK\t" cid "\t" tref
            }' "$sf")
        [ -n "$rows" ] || continue
        # Here-document, not a pipe: the loop must run in this shell so err() can set fail.
        while IFS="$tab" read -r kind cid tref; do
            if [ "$kind" = "NOSTATUS" ]; then
                err "Criterion $cid in $sf has no status: add [verified], [untested: <reason>] or [drift: <reason>]"
                continue
            fi
            if [ "$tref" = "MISSING" ] || [ "$tref" = "none" ]; then
                err "Verified criterion $cid in $sf is missing a 'Test: <path>::<test name>' line"
                continue
            fi
            tpath=${tref%%::*}
            tname=""
            case "$tref" in *::*) tname=${tref##*::} ;; esac
            if [ ! -f "$tpath" ]; then
                err "Verified criterion $cid in $sf references missing test file: $tpath"
                continue
            fi
            if [ -n "${SDD_TEST_PATHS:-}" ]; then
                in_test_path=0
                for tp in $SDD_TEST_PATHS; do
                    case "$tpath" in "$tp"|"$tp"/*) in_test_path=1 ;; esac
                done
                if [ "$in_test_path" -eq 0 ]; then
                    err "Verified criterion $cid test file '$tpath' is outside SDD_TEST_PATHS ($SDD_TEST_PATHS)"
                    continue
                fi
            fi
            grep -qF "$cid" "$tpath" || err "Verified criterion $cid is not cited inside its test file: $tpath"
            if [ -n "$tname" ] && ! grep -qF "$tname" "$tpath"; then
                err "Verified criterion $cid names test '$tname', which is not in $tpath"
            fi
        done <<EOF
$rows
EOF
    done

    # shellcheck disable=SC2086
    drift_items=$(grep -nE '\[drift:[^]]+\]' $spec_files || true)
    [ -z "$drift_items" ] || say INFO "Active [drift] criteria (fix pending):
$drift_items"
    # shellcheck disable=SC2086
    untested_items=$(grep -nE '\[untested:[^]]+\]' $spec_files || true)
    [ -z "$untested_items" ] || say INFO "Active [untested] criteria:
$untested_items"

    if [ -f specs/INDEX.md ]; then
        caps=$(index_caps)
        for sf in $spec_files; do
            cap=$(basename "$(dirname "$sf")")
            printf '%s\n' "$caps" | grep -qxF "$cap" || err "Capability '$cap' ($sf) has no row in specs/INDEX.md"
        done
    else
        err "specs/INDEX.md is missing"
    fi
}

# Paths named in specs/INDEX.md (Code paths) and docs/architecture.md (module Path) must exist.
check_paths() {
    rows=$( { table_paths specs/INDEX.md 3 | sed 's/^/specs\/INDEX.md capability /'
              table_paths docs/architecture.md 2 | sed 's/^/docs\/architecture.md module /'; } )
    [ -n "$rows" ] || return 0
    while IFS="$tab" read -r owner cp; do
        case "$cp" in *'*'*|*'?'*|*'['*) continue ;; esac
        if [ ! -e "$cp" ]; then
            msg="Path '$cp' of $owner does not exist. Update the map."
            if [ "$strict" -eq 1 ]; then err "$msg"; else warn "$msg"; fi
        fi
    done <<EOF
$rows
EOF
}

# section <file> <heading>: prints the non-empty lines under "## <heading>" up to the next "## ".
section() {
    awk -v h="## $2" '$0 == h { on = 1; next } /^## / { on = 0 } on && NF' "$1"
}

# C-05: every ADR is indexed, its "Do not" line reaches the index, and what it supersedes says so.
check_decisions() {
    adr_files=$(find docs/decisions -maxdepth 1 -name 'ADR-*.md' 2>/dev/null | sort || true)
    [ -n "$adr_files" ] || return 0
    idx=docs/decisions/INDEX.md
    if [ ! -f "$idx" ]; then
        err "$idx is missing"
        return 0
    fi
    index_do_not=$(section "$idx" "Do not")
    for af in $adr_files; do
        adr_id=$(basename "$af" | sed -E 's/^(ADR-[0-9]+).*/\1/')
        grep -qF "$adr_id" "$idx" || err "Decision record '$(basename "$af")' is missing from $idx"
        do_not=$(section "$af" "Do not" | grep -viE '^(none\.?|<.*>)$' || true)
        if [ -n "$do_not" ] && ! printf '%s\n' "$index_do_not" | grep -qF "($adr_id)"; then
            err "$adr_id has a 'Do not' line that is missing from the 'Do not' list in $idx (end it with '($adr_id)')"
        fi
        for old in $(sed -nE 's/^- Supersedes: *(.*)$/\1/p' "$af" | grep -oE 'ADR-[0-9]+' || true); do
            old_file=$(find docs/decisions -maxdepth 1 -name "$old-*.md" | head -n 1)
            if [ -z "$old_file" ]; then
                err "$adr_id supersedes $old, which has no file in docs/decisions/"
            elif ! grep -qiE '^- Status:.*superseded' "$old_file"; then
                err "$adr_id supersedes $old, but $old_file does not have 'Status: superseded by $adr_id'"
            fi
        done
    done
}

open_changes() {
    find changes -mindepth 1 -maxdepth 1 -type d ! -name 'archive' 2>/dev/null | sort || true
}

report_open_changes() {
    for d in $(open_changes); do
        files=$(ls "$d"/change.md "$d"/tasks.md 2>/dev/null || true)
        # shellcheck disable=SC2086
        step=$( [ -z "$files" ] || grep -hE '^- \*\*Current step:\*\*' $files | head -n 1 | sed -E 's/^- \*\*Current step:\*\* *//')
        # shellcheck disable=SC2086
        done_n=$( [ -z "$files" ] || cat $files | grep -cE '^[[:space:]]*- \[[xX]\]' || true)
        # shellcheck disable=SC2086
        open_n=$( [ -z "$files" ] || cat $files | grep -cE '^[[:space:]]*- \[ \]' || true)
        if [ -z "$step" ]; then
            warn "Open change $d has no Handoff 'Current step' in change.md or tasks.md"
        elif printf '%s' "$step" | grep -q '<'; then
            warn "Open change $d: Handoff 'Current step' is still the template placeholder"
        else
            say INFO "Open change $d - current step: $step; checklist ${done_n:-0}/$(( ${done_n:-0} + ${open_n:-0} )) done"
        fi
    done
}

# Pull-request checks against a base ref.
check_diff() {
    git rev-parse --verify --quiet "$base" >/dev/null || { err "--diff: unknown ref '$base'"; return 0; }
    changed=$(git diff --name-only "$base...HEAD")
    code_files=""
    for f in $changed; do
        case "$f" in
            specs/*|docs/*|changes/*|.github/*|.agents/*|*.md) ;;
            *) code_files="$code_files $f" ;;
        esac
    done
    sdd_changed=$(printf '%s\n' "$changed" | grep -E '^(specs|changes)/' || true)

    # An open change may be reviewed as a proposal-only PR, but code must not merge before it is archived.
    open=$(open_changes)
    if [ -n "$open" ] && [ -n "$code_files" ]; then
        err "Code changed while change folders are unarchived. Archive them before merge (sdd-change cycle step 7):
$open"
    fi

    if [ -n "$code_files" ] && [ -z "$sdd_changed" ] \
        && ! git log "$base..HEAD" --format=%B | grep -qi 'sdd:no-spec-change'; then
        # shellcheck disable=SC2086
        caps=$(affected_caps $code_files | tr '\n' ' ')
        warn "Code changed without specs/ or changes/. Capabilities touched: ${caps:-unmapped}. Confirm no behavior drifted, or add 'sdd:no-spec-change' to a commit message."
    fi

    spec_changed=$(printf '%s\n' "$changed" | grep -E '^specs/[^/]+/spec\.md$' || true)
    archive_added=$(git diff --name-only --diff-filter=A "$base...HEAD" -- changes/archive/ || true)
    if [ -n "$spec_changed" ] && [ -z "$archive_added" ] \
        && ! git log "$base..HEAD" --format=%B | grep -qi 'sdd:light'; then
        warn "specs/*/spec.md changed without a new folder in changes/archive/ or an 'sdd:light' commit. Confirm this is a bug-fix status update, not a direct spec edit."
    fi

    new_drift=$(git diff "$base...HEAD" -- specs/ | grep -E '^\+.*\[drift:' | grep -vE '^\+\+\+ ' || true)
    [ -z "$new_drift" ] || warn "This PR adds [drift] criteria:
$new_drift"

    # C-06. A criterion change is "substantive" when the criterion is added, removed, or its
    # WHEN/THEN text changes. A status-only edit ([verified] -> [untested: ...]) is not, so it
    # cannot license dropping a test.
    spec_delta=$(git diff "$base...HEAD" -- specs/ | awk '
        /^[-+]/ && !/^(---|\+\+\+) / {
            sign = substr($0, 1, 1); line = substr($0, 2)
            if (!match(line, /^- \*\*R-[A-Za-z0-9_-]+-[0-9]+\.[a-z]+\*\*/)) next
            id = substr(line, 5, RLENGTH - 6)
            txt = substr(line, RLENGTH + 1); gsub(/\[[^]]*\]/, "", txt); gsub(/[[:space:]]+/, " ", txt)
            st = (line ~ /\[verified\]/) ? "v" : "o"
            if (sign == "-") { old[id] = txt; ost[id] = st } else { new[id] = txt; nst[id] = st }
            ids[id] = 1
        }
        END {
            for (id in ids) {
                if (!(id in old) || !(id in new) || old[id] != new[id]) print "SUBST\t" id
                else if (ost[id] == "v" && nst[id] == "o") print "DOWN\t" id
            }
        }')
    subst_ids=$(printf '%s\n' "$spec_delta" | sed -n 's/^SUBST.//p')
    down_ids=$(printf '%s\n' "$spec_delta" | sed -n 's/^DOWN.//p' | tr '\n' ' ')
    [ -z "$down_ids" ] || warn "Criteria downgraded from [verified] with unchanged text (needs reviewer approval): $down_ids"

    id_re='R-[A-Za-z0-9_-]+-[0-9]+\.[a-z]+'
    test_diff=$(git diff "$base...HEAD" -- . ':!specs/' ':!docs/' ':!changes/' ':!.agents/' ':!.github/' ':!scripts/sdd-check.sh')
    removed_ids=$(printf '%s\n' "$test_diff" | grep -E '^-' | grep -vE '^--- ' | grep -oE "$id_re" | sort -u || true)
    added_ids=$(printf '%s\n' "$test_diff" | grep -E '^\+' | grep -vE '^\+\+\+ ' | grep -oE "$id_re" | sort -u || true)
    lost=""
    for id in $removed_ids; do
        printf '%s\n' "$added_ids" | grep -qxF "$id" && continue
        printf '%s\n' "$subst_ids" | grep -qxF "$id" && continue
        lost="$lost $id"
    done
    [ -z "$lost" ] || err "C-06: tests no longer cite these criteria, and the spec does not add, remove or reword them:$lost"

    skip_re='(pytest\.mark\.(skip|xfail)|pytest\.skip\(|unittest\.skip|(it|test|describe)\.(skip|only|todo)\(|(^|[^A-Za-z_.])(xit|xdescribe|xtest)\(|@(Disabled|Ignore)|t\.Skip(Now|f)?\(|#\[ignore\]|Skip *= *")'
    skips=$(printf '%s\n' "$test_diff" | grep -E '^\+' | grep -vE '^\+\+\+ ' | grep -E "$skip_re" || true)
    if [ -n "$skips" ] && [ -z "$subst_ids" ]; then
        err "C-06: test skips added without a substantive spec change:
$skips"
    fi
}

while [ $# -gt 0 ]; do
    case "$1" in
        --strict) strict=1; shift ;;
        --diff) base="${2:?--diff needs a base ref}"; shift 2 ;;
        --affected) shift; affected_caps "$@"; exit 0 ;;
        *) echo "usage: sdd-check.sh [--strict] [--diff <base-ref>] | --affected <path>..." >&2; exit 2 ;;
    esac
done

check_specs
check_paths
check_decisions
check_line_budget AGENTS.md 80 120
check_line_budget specs/INDEX.md 100 150
check_line_budget docs/decisions/INDEX.md 100 150
report_open_changes
[ -z "$base" ] || check_diff

if [ "$fail" -ne 0 ]; then
    exit 1
fi
echo "OK: SDD integrity checks passed."
