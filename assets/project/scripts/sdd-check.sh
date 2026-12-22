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
#   9. [drift: YYYY-MM-DD <reason>] carries the date it was found; drift older than
#      SDD_DRIFT_MAX_DAYS (default 30) is reported.
#  10. C-04 (heuristic): a module's files do not name the path (or dotted path) of a module
#      that docs/architecture.md does not let it depend on. Mark a deliberate line `sdd:allow-dep`.
#  11. An open change's Handoff is not older than the latest commit or uncommitted edit to its
#      capability's Code paths.
#  12. C-07: .agents/skills/model-routing/SKILL.md and its quota.sh exist, AGENTS.md names the file,
#      it has a "Models as of: YYYY-MM-DD" line (warn when older than SDD_ROUTING_MAX_DAYS,
#      default 90) and a tier table with tiers 1 to 3 that names only claude-* and gemini-* models,
#      each in one tier, and no Orchestrator or Argon model.
#  13. Requirements without an "Index:" line, specs over 20 KB and requirements over 3 KB (warn).
#  14. Commands still "not set" in AGENTS.md although the repository has code (warn).
# --strict: budgets fail at 120 / 150 lines; missing paths fail.
# --diff <base-ref>: pull-request checks against <base-ref> (see check_diff below).
# --red-green: with --diff and SDD_TEST_CMD (e.g. 'pytest {path}::{name}'), each criterion this
#      PR newly marks [verified] must pass on HEAD and fail with the PR's non-test code reverted.
#      Needs a clean work tree. 'sdd:existing-behavior <ID>' in a commit message downgrades a
#      pass-on-base to a warning (a spec gap documenting behavior that already existed).
# --affected <path>...: print the capabilities whose Code paths cover the given paths, then exit.
# --index [<word>...]: print the alphabetical index "term -> requirement IDs" built from the specs'
#      "Index:" lines, headings and specs/INDEX.md; with words, only the entries that match one.
# --show <ID>...: print those requirements with their criteria, and the IDs they refer to.
# --compact <spec.md>...: compare the work tree with HEAD the way an "sdd:compact" commit is checked.
# SDD_SKIP_PATTERN: extra ERE alternatives for the C-06 test-skip detector.
#
# Usage: [SDD_TEST_PATHS="tests"] sh scripts/sdd-check.sh [--strict] [--diff <base-ref> [--red-green]]
#        sh scripts/sdd-check.sh --affected <path>... | --index [<word>...] | --show <ID>... | --compact <spec.md>...

set -eu

strict=0
base=""
red_green=0
verified_rows=""
tab=$(printf '\t')
fail=0
# awk function: dn("YYYY-MM-DD") is a day number, so dn(a) - dn(b) is an age in days.
dn_awk='function dn(s,  y, m, d) { y = substr(s, 1, 4) + 0; m = substr(s, 6, 2) + 0; d = substr(s, 9, 2) + 0
    if (m < 3) { y--; m += 12 }
    return 365 * y + int(y / 4) - int(y / 100) + int(y / 400) + int((153 * (m - 3) + 2) / 5) + d }'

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

# A requirement is a "### <ID>: <name>" block, up to the next heading of level 1 to 3.
req_head='^### [A-Z]+-[A-Za-z0-9_-]+:'

all_specs() { find specs -mindepth 2 -maxdepth 2 -name 'spec.md' 2>/dev/null | sort; }

# show_index [<word>...]: "term -> IDs" in alphabetical order.
show_index() {
    {
        # shellcheck disable=SC2046
        [ -z "$(all_specs)" ] || awk -v head="$req_head" '
            $0 ~ head { id = $2; sub(/:$/, "", id); t = $0; sub(/^### [^:]*: */, "", t); print t "\t" id; next }
            /^#/ && !/^####/ { id = "" }
            id != "" && /^Index:/ {
                sub(/^Index: */, ""); n = split($0, terms, / *, */)
                for (i = 1; i <= n; i++) if (terms[i] != "") print terms[i] "\t" id
            }' $(all_specs)
        [ ! -f specs/INDEX.md ] || awk -F'|' 'NF >= 5 {
            cap = $2; gsub(/[ `]/, "", cap)
            if (cap == "" || cap == "Capability" || cap ~ /^:?-+:?$/) next
            sum = $(NF - 1); gsub(/^ +| +$/, "", sum)
            print "[capability] " cap " - " sum "\t" ($3 ~ /not yet written/ ? "no spec yet" : "specs/" cap "/spec.md")
        }' specs/INDEX.md
    } | LC_ALL=C sort -f -u | awk -F'\t' -v words="$(printf '%s\n' "$@" | tr '\n' '\t')" '
        BEGIN { n = split(tolower(words), w, "\t") }
        {
            hit = 0; any = 0
            for (i = 1; i <= n; i++) if (w[i] != "") { any = 1; if (index(tolower($0), w[i])) hit = 1 }
            if (any && !hit) next
            if (tolower($1) == tolower(term)) { ids = ids ", " $2; next }
            if (term != "") print term " -> " ids
            term = $1; ids = $2
        }
        END {
            if (term != "") { print term " -> " ids; exit }
            print "No index entry matches. Try other words, or --index alone for the whole index."; exit 1
        }'
}

# show_reqs <ID>...: the requirement blocks; a criterion ID shows its requirement.
show_reqs() {
    rc=0
    for want in "$@"; do
        want=${want%%.*}
        # shellcheck disable=SC2046
        [ -n "$(all_specs)" ] && awk -v want="$want" '
            /^#/ && !/^####/ { on = 0 }
            index($0, "### " want ":") == 1 { on = 1; found = 1; print "<!-- " FILENAME " -->" }
            on {
                print; rest = $0
                while (match(rest, /(R|FR)-[A-Za-z0-9_-]+-[0-9]+/)) {
                    id = substr(rest, RSTART, RLENGTH); rest = substr(rest, RSTART + RLENGTH)
                    if (id != want && !(id in seen)) { seen[id] = 1; refs = refs " " id }
                }
            }
            END { if (refs != "") print "Refers to:" refs "\n"; exit !found }' $(all_specs) \
            || { echo "No requirement $want in specs/." >&2; rc=1; }
    done
    return $rc
}

# req_rows (stdin: spec text): "<ID><TAB><1 if it has Index:><TAB><bytes><TAB><text>" per requirement.
# The text leaves out statuses, Test: and Index: lines, so it changes only when the meaning may have.
req_rows() {
    LC_ALL=C awk -v head="$req_head" '
        function flush() { if (id != "") { gsub(/[[:space:]]+/, " ", txt); print id "\t" idx "\t" size "\t" txt }; id = "" }
        /^#/ && !/^####/ { flush() }
        $0 ~ head { id = $2; sub(/:$/, "", id); txt = ""; idx = 0; size = 0 }
        id == "" { next }
        { size += length($0) + 1 }
        /^Index: *[^ <]/ { idx = 1; next }
        /^Index:/ || /^[[:space:]]*Test:/ { next }
        { line = $0; if (line ~ /^- \*\*/) sub(/\[(verified|untested|drift)[^]]*\]/, "", line); txt = txt " " line }
        END { flush() }'
}

# spec_facts (stdin: spec text): what a compaction must keep. "ID" rows are requirement IDs and each
# criterion with its status and test; "FACT" rows are the numbers and `code` values in the text.
spec_facts() {
    LC_ALL=C awk -v head="$req_head" '
        /^Index:/ { next }
        $0 ~ head { id = $2; sub(/:$/, "", id); print "ID\t" id; sub(/^### [^:]*:/, "") }
        /^[[:space:]]*Test:/ { sub(/^[[:space:]]*/, ""); print "ID\t" crit " " $0; next }
        /^- \*\*[A-Z]+-[^*]+\*\*/ {
            crit = $2; gsub(/\*/, "", crit); st = ""
            if (match($0, /\[(verified|untested|drift)[^]]*\]/)) { st = substr($0, RSTART, RLENGTH); $0 = substr($0, RSTART + RLENGTH) }
            print "ID\t" crit " " st
        }
        {
            while (match($0, /`[^`]+`/)) { print "FACT\t" substr($0, RSTART, RLENGTH); $0 = substr($0, 1, RSTART - 1) " " substr($0, RSTART + RLENGTH) }
            gsub(/[A-Z]+-[A-Za-z0-9_-]+-[0-9]+(\.[a-z]+)?/, " ")
            while (match($0, /[0-9][0-9.,:]*/)) {
                n = substr($0, RSTART, RLENGTH); $0 = substr($0, RSTART + RLENGTH)
                sub(/[.,:]+$/, "", n); print "FACT\t" n
            }
        }' | LC_ALL=C sort -u
}

# compact_check <label> <old spec file> <new spec file>: fails when a compaction lost something.
compact_check() {
    spec_facts < "$2" > "$2.facts"; spec_facts < "$3" > "$3.facts"
    lost=$(LC_ALL=C comm -23 "$2.facts" "$3.facts")
    added=$(LC_ALL=C comm -13 "$2.facts" "$3.facts" | grep '^ID' || true)
    [ -z "$lost$added" ] || err "Compaction of $1 must keep every ID, status, test link, number and \`code\` value.
Lost:
${lost:-none}
New IDs, statuses or tests:
${added:-none}"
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
            verified_rows="$verified_rows$cid$tab$tpath$tab$tname
"
        done <<EOF
$rows
EOF
    done

    # shellcheck disable=SC2086
    rows=$(cat $spec_files | req_rows)
    no_index=$(printf '%s\n' "$rows" | awk -F'\t' '$1 != "" && $2 == 0 { printf "%s ", $1 }')
    [ -z "$no_index" ] || warn "Requirements without an 'Index: <terms>' line: $no_index"
    big=$(printf '%s\n' "$rows" | awk -F'\t' '$3 > 3072 { printf "%s (%d bytes) ", $1, $3 }')
    for sf in $spec_files; do
        size=$(wc -c < "$sf" | tr -d ' ')
        [ "$size" -le 20480 ] || big="$big$sf ($size bytes) "
    done
    [ -z "$big" ] || warn "Over 3 KB per requirement or 20 KB per spec; suggest /compact-spec to the user: $big"

    # shellcheck disable=SC2086
    drift_items=$(grep -nE '\[drift:[^]]+\]' $spec_files || true)
    [ -z "$drift_items" ] || say INFO "Active [drift] criteria (fix pending):
$drift_items"
    # shellcheck disable=SC2086
    undated=$(grep -nE '\[drift:[^]]+\]' $spec_files | grep -vE '\[drift: *[0-9]{4}-[0-9]{2}-[0-9]{2} [^]]+\]' || true)
    [ -z "$undated" ] || err "Drift must read [drift: YYYY-MM-DD <reason>], the date it was found:
$undated"
    # shellcheck disable=SC2086
    old_drift=$(grep -hoE '\*\*R-[^*]+\*\* \[drift: *[0-9]{4}-[0-9]{2}-[0-9]{2}' $spec_files 2>/dev/null \
        | awk -v today="${SDD_TODAY:-$(date +%Y-%m-%d)}" -v max="${SDD_DRIFT_MAX_DAYS:-30}" "$dn_awk"'
            { id = $0; sub(/^\*\*/, "", id); sub(/\*\*.*/, "", id); dt = substr($0, length($0) - 9)
              age = dn(today) - dn(dt); if (age > max) printf "%s (%d days) ", id, age }')
    [ -z "$old_drift" ] || warn "Drift older than ${SDD_DRIFT_MAX_DAYS:-30} days; fix it or re-plan: $old_drift"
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

# A command left "not set" at bootstrap must be filled in once the repository has code.
check_commands() {
    unset_cmds=$(sed -nE 's/^- (Build|Lint|Type-check|Test): not set.*/\1/p' AGENTS.md 2>/dev/null | tr '\n' ' ')
    [ -n "$unset_cmds" ] || return 0
    code=$(find . -type f ! -path './.*' ! -path './specs/*' ! -path './docs/*' ! -path './changes/*' \
        ! -path './scripts/sdd-check.sh' ! -path './scripts/protect-branch.sh' ! -name '*.md' ! -name 'LICENSE*' 2>/dev/null | head -n 1)
    [ -z "$code" ] || warn "AGENTS.md has commands 'not set' ($unset_cmds) but the repository has code ($code). Ask for them, then add each to AGENTS.md and to the CI project-checks step; write 'none' for one the project does not need."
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

# C-04 heuristic: modules may only name the paths of modules in their "May depend on" column.
check_deps() {
    arch=docs/architecture.md
    [ -f "$arch" ] || return 0
    mods=$(awk -F'|' 'NF >= 6 {
        name = $2; gsub(/[ `]/, "", name)
        if (name == "" || name == "Module" || name ~ /^:?-+:?$/) next
        p = $3; paths = ""
        while (match(p, /`[^`]+`/)) { paths = paths " " substr(p, RSTART + 1, RLENGTH - 2); p = substr(p, RSTART + RLENGTH) }
        deps = $5; gsub(/[ `]/, "", deps)
        if (paths != "") print name "\t" substr(paths, 2) "\t," deps ","
    }' "$arch")
    [ "$(printf '%s\n' "$mods" | grep -c .)" -ge 2 ] || return 0
    while IFS="$tab" read -r a a_paths a_deps; do
        while IFS="$tab" read -r b b_paths _; do
            [ "$a" = "$b" ] && continue
            case "$a_deps" in *",$b,"*) continue ;; esac
            for ap in $a_paths; do
                ap=${ap%/}
                [ -e "$ap" ] || continue
                for bp in $b_paths; do
                    bp=${bp%/}
                    case "$ap/" in "$bp"/*) continue ;; esac
                    case "$bp/" in "$ap"/*) continue ;; esac
                    dotted=$(printf '%s' "$bp" | tr '/' '.')
                    hits=$(grep -rnF -e "$bp" -e "$dotted" "$ap" 2>/dev/null | grep -v 'sdd:allow-dep' | head -n 5 || true)
                    [ -z "$hits" ] || err "C-04: module '$a' references '$bp' of module '$b', which docs/architecture.md does not allow:
$hits"
                done
            done
        done <<EOF2
$mods
EOF2
    done <<EOF
$mods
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

# C-07: the model-routing file keeps its structure and names only Claude and Gemini models.
check_routing() {
    r=.agents/skills/model-routing/SKILL.md
    for f in "$r" "${r%/*}/quota.sh"; do
        [ -f "$f" ] || { err "C-07: $f is missing. Restore it from the sdd-bootstrap template."; return 0; }
    done
    grep -qF "$r" AGENTS.md 2>/dev/null \
        || err "C-07: AGENTS.md does not name $r. Restore its 'Sub-agents' section from the sdd-bootstrap template."
    as_of=$(sed -nE 's/^Models as of: ([0-9]{4}-[0-9]{2}-[0-9]{2})$/\1/p' "$r" | head -n 1)
    if [ -z "$as_of" ]; then
        err "C-07: $r has no 'Models as of: YYYY-MM-DD' line. Add one with the date the tier table was last checked."
    else
        max=${SDD_ROUTING_MAX_DAYS:-90}
        age=$(echo "$as_of" | awk -v today="${SDD_TODAY:-$(date +%Y-%m-%d)}" "$dn_awk"'{ print dn(today) - dn($0) }')
        [ "$age" -le "$max" ] || warn "C-07: $r models are $age days old (as of $as_of, limit $max). Check the current catalog, then update the table and the date."
    fi
    problems=$(awk -F'|' '
        $0 == "| Tier | Effort | Work | Models | Quota command |" { t = 1; seen = 1; next }
        !/^\|/ { t = 0; next }
        !t || /^\|[-:| ]+$/ { next }
        {
            tier = $2; gsub(/[^0-9]/, "", tier); tiers[tier] = 1
            e = $3; gsub(/ /, "", e)
            if (e !~ /^(low|medium|high)$/) print "tier " tier " has effort \"" e "\". Use low, medium or high."
            c = $5; n = 0
            while (match(c, /`[^`]+`/)) {
                tok = substr(c, RSTART + 1, RLENGTH - 2); c = substr(c, RSTART + RLENGTH); n++
                if (tolower(tok) ~ /orchestrator|argon/) print "tier " tier ": `" tok "` is an Orchestrator or Argon model, which is never routed. Replace it."
                else if (tok !~ /^(claude|gemini)-/) print "tier " tier ": `" tok "` is not a claude-* or gemini-* model. Other families are not routed."
                else if ((tok in home) && home[tok] != tier) print "`" tok "` is in tiers " home[tok] " and " tier ". A model belongs to one tier."
                home[tok] = tier
            }
            if (n == 0) print "tier " tier " has a row with no backticked model ID. Add one."
        }
        END {
            if (!seen) { print "the tier table (header \"| Tier | Effort | Work | Models | Quota command |\") is missing. Restore it."; exit }
            for (i = 1; i <= 4; i++) if (!(i in tiers)) print "the tier table has no tier " i " row. Restore it."
        }' "$r")
    [ -n "$problems" ] || return 0
    while IFS= read -r line; do err "C-07: $r: $line"; done <<EOF
$problems
EOF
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
        handoff_fresh "$d"
    done
}

# Warns when the capability's code moved on after the change folder was last touched.
handoff_fresh() {
    git rev-parse --git-dir >/dev/null 2>&1 || return 0
    cap=$(sed -nE 's/^- \*\*Capability:\*\* *`([^`]+)`.*/\1/p' "$1"/change.md "$1"/proposal.md 2>/dev/null | head -n 1)
    cps=$(index_code_paths | awk -F'\t' -v c="$cap" '$1 == c { print $2 }')
    if [ -z "$cps" ]; then
        set -- "$1" . ':!specs/' ':!docs/' ':!changes/' ':!.github/' ':!.agents/' ':!.claude/' ':!*.md'
    else
        # shellcheck disable=SC2086
        set -- "$1" $cps
    fi
    d=$1; shift
    t_change=$(git log -1 --format=%ct -- "$d" 2>/dev/null || true)
    t_code=$(git log -1 --format=%ct -- "$@" 2>/dev/null || true)
    if [ -n "$t_change" ] && [ -n "$t_code" ] && [ "$t_code" -gt "$t_change" ]; then
        warn "Open change $d: code was committed after its Handoff was last updated. Update the Handoff."
    elif [ -n "$(git status --porcelain -- "$@" 2>/dev/null)" ] && [ -z "$(git status --porcelain -- "$d" 2>/dev/null)" ]; then
        warn "Open change $d: uncommitted code edits, but the Handoff is unchanged. Update the Handoff."
    fi
}

# spec_delta <git diff range...>: criterion changes as SUBST, DOWN and NEWV rows (see check_diff).
spec_delta() {
    git diff "$@" -- specs/ | awk '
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
                if ((id in new) && nst[id] == "v" && (!(id in old) || ost[id] != "v" || old[id] != new[id])) print "NEWV\t" id
            }
        }'
}

# Each "sdd:compact" commit touches only spec.md files and loses nothing.
check_compactions() {
    tmp=$(mktemp -d)
    for c in $compactions; do
        for f in $(git diff-tree --no-commit-id --name-only -r "$c"); do
            case "$f" in
                specs/*/spec.md)
                    git show "$c^:$f" > "$tmp/old" 2>/dev/null || : > "$tmp/old"
                    git show "$c:$f" > "$tmp/new" 2>/dev/null || : > "$tmp/new"
                    compact_check "$f" "$tmp/old" "$tmp/new" ;;
                *) err "'sdd:compact' commit $(git rev-parse --short "$c") changes $f. A compaction commit changes only specs/<capability>/spec.md." ;;
            esac
        done
    done
    rm -rf "$tmp"
}

# Spec reuse: a new capability needs a stated reason, and is named after behavior, not a ticket number.
check_new_capabilities() {
    reasons=$(git log "$base..HEAD" --format=%B; git diff "$base...HEAD" -- changes/ | sed -n 's/^+//p')
    for f in $(git diff --no-renames --name-only --diff-filter=A "$base...HEAD" -- specs/ | grep -E '^specs/[^/]+/spec\.md$' || true); do
        cap=$(basename "$(dirname "$f")")
        case "$cap" in [0-9]*) err "New capability '$cap' is named like a ticket. Name the behavior, or extend the capability that owns it." ; continue ;; esac
        git show "$base:specs/INDEX.md" 2>/dev/null | grep -qE "^\| *\`?$cap\`? *\|" && continue
        printf '%s\n' "$reasons" | grep 'New capability:' | grep -v '<' | grep -F "\`$cap\`" | grep -qi 'ruled out: *[^ ]' \
            || err "New capability '$cap' has no reason. Reuse the spec that owns the behavior, or add to the change or a commit message: New capability: \`$cap\` - <reason>; ruled out: <capabilities considered, or none exist>"
    done
}

# A requirement that is new or reworded in this PR carries index terms.
check_new_index_terms() {
    tmp=$(mktemp)
    for f in $(git ls-tree -r --name-only "$base" -- specs/ | grep -E '^specs/[^/]+/spec\.md$' || true); do
        git show "$base:$f"
    done | req_rows > "$tmp"
    # shellcheck disable=SC2046
    missing=$([ -z "$(all_specs)" ] || cat $(all_specs) | req_rows | awk -F'\t' -v old="$tmp" '
        BEGIN { while ((getline l < old) > 0) { split(l, p, "\t"); was[p[1]] = p[4] } }
        $2 == 0 && (!($1 in was) || was[$1] != $4) { printf "%s ", $1 }')
    rm -f "$tmp"
    [ -z "$missing" ] || err "New or reworded requirements without an 'Index: <term>, <term>' line: $missing"
}

# Pull-request checks against a base ref.
check_diff() {
    git rev-parse --verify --quiet "$base" >/dev/null || { err "--diff: unknown ref '$base'"; return 0; }
    changed=$(git diff --name-only "$base...HEAD")
    compactions=$(git log --no-merges --format='%H %s' "$base..HEAD" | awk '$2 == "sdd:compact" { print $1 }')
    others=$(git log --no-merges --format='%H %s' "$base..HEAD" | awk '$2 != "sdd:compact" { print $1 }')
    check_compactions
    check_new_capabilities
    check_new_index_terms
    code_files=""
    for f in $changed; do
        case "$f" in
            specs/*|docs/*|changes/*|.github/*|.agents/*|.claude/*|*.md) ;;
            scripts/sdd-check.sh|scripts/protect-branch.sh) ;;
            *) code_files="$code_files $f" ;;
        esac
    done
    sdd_changed=$(printf '%s\n' "$changed" | grep -E '^(specs|changes)/' || true)

    # An open change may be reviewed as a proposal-only PR, but code must not merge before it is archived.
    open=$(open_changes)
    if [ -n "$open" ] && [ -n "$code_files" ]; then
        err "Code changed while change folders are unarchived. Archive them before merge (sdd-change cycle step 6):
$open"
    fi

    if [ -n "$code_files" ] && [ -z "$sdd_changed" ] \
        && ! git log "$base..HEAD" --format=%B | grep -qi 'sdd:no-spec-change'; then
        # shellcheck disable=SC2086
        caps=$(affected_caps $code_files | tr '\n' ' ')
        warn "Code changed without specs/ or changes/. Capabilities touched: ${caps:-unmapped}. Confirm no behavior drifted, or add 'sdd:no-spec-change' to a commit message."
    fi

    spec_changed=$(printf '%s\n' "$changed" | grep -E '^specs/[^/]+/spec\.md$' || true)
    if [ -n "$compactions" ]; then
        spec_changed=$(for c in $others; do git diff-tree --no-commit-id --name-only -r "$c"; done | grep -E '^specs/[^/]+/spec\.md$' | sort -u || true)
    fi
    archive_added=$(git diff --name-only --diff-filter=A "$base...HEAD" -- changes/archive/ || true)
    light=0
    git log "$base..HEAD" --format=%B | grep -qi 'sdd:light' && light=1
    if [ "$light" -eq 1 ]; then
        n_specs=$(printf '%s\n' "$spec_changed" | grep -c . || true)
        reqs=$(git diff "$base...HEAD" -- specs/ | grep -E '^[-+]' | grep -vE '^(---|\+\+\+) ' \
            | grep -oE '(### |\*\*)R-[A-Za-z0-9_-]+-[0-9]+' | sed -E 's/^(### |\*\*)//' | sort -u | grep -c . || true)
        removed_reqs=$(git diff "$base...HEAD" -- specs/ | grep -E '^-### R-' || true)
        if [ "$n_specs" -gt 1 ] || [ "$reqs" -gt 1 ] || [ -n "$removed_reqs" ]; then
            err "'sdd:light' allows one spec file and one requirement, added or modified, nothing removed. This PR touches $n_specs spec file(s) and $reqs requirement(s). Use a change folder."
        fi
    fi
    if [ -n "$spec_changed" ] && [ -z "$archive_added" ] && [ "$light" -eq 0 ]; then
        warn "specs/*/spec.md changed without a new folder in changes/archive/ or an 'sdd:light' commit. Confirm this is a bug-fix status update, not a direct spec edit."
    fi

    new_drift=$(git diff "$base...HEAD" -- specs/ | grep -E '^\+.*\[drift:' | grep -vE '^\+\+\+ ' || true)
    [ -z "$new_drift" ] || warn "This PR adds [drift] criteria:
$new_drift"

    # C-06. A criterion change is "substantive" when the criterion is added, removed, or its
    # WHEN/THEN text changes. A status-only edit ([verified] -> [untested: ...]) is not, so it
    # cannot license dropping a test.
    delta=$(spec_delta "$base...HEAD")
    if [ -n "$compactions" ]; then
        # Wording changed by a compaction is not a spec change: keep only what other commits did.
        real=$(for c in $others; do spec_delta "$c^" "$c"; done)
        delta=$(printf '%s\n' "$delta" | while IFS= read -r l; do
            if printf '%s\n' "$real" | grep -qxF -- "$l"; then printf '%s\n' "$l"; fi; done)
    fi
    subst_ids=$(printf '%s\n' "$delta" | sed -n 's/^SUBST.//p')
    down_ids=$(printf '%s\n' "$delta" | sed -n 's/^DOWN.//p' | tr '\n' ' ')
    [ -z "$down_ids" ] || warn "Criteria downgraded from [verified] with unchanged text (needs reviewer approval): $down_ids"

    id_re='R-[A-Za-z0-9_-]+-[0-9]+\.[a-z]+'
    test_diff=$(git diff "$base...HEAD" -- . ':!specs/' ':!docs/' ':!changes/' ':!.agents/' ':!.claude/' ':!.github/' ':!scripts/sdd-check.sh')
    removed_ids=$(printf '%s\n' "$test_diff" | grep -E '^-' | grep -vE '^--- ' | grep -oE "$id_re" | sort -u || true)
    added_ids=$(printf '%s\n' "$test_diff" | grep -E '^\+' | grep -vE '^\+\+\+ ' | grep -oE "$id_re" | sort -u || true)
    lost=""
    for id in $removed_ids; do
        printf '%s\n' "$added_ids" | grep -qxF "$id" && continue
        printf '%s\n' "$subst_ids" | grep -qxF "$id" && continue
        lost="$lost $id"
    done
    [ -z "$lost" ] || err "C-06: tests no longer cite these criteria, and the spec does not add, remove or reword them:$lost"

    skip_re='(pytest\.mark\.(skip|xfail)|pytest\.skip\(|unittest\.skip|(it|test|describe|context)\.(skip|only|todo)\(|(^|[^A-Za-z_.])(xit|xdescribe|xtest|xcontext|pending)\(|@(Disabled|Ignore)|\[Ignore|t\.Skip(Now|f)?\(|#\[ignore\]|Skip *= *"|markTestSkipped|markTestIncomplete|XCTSkip|@tag :skip|^\+[[:space:]]*skip([[:space:](]|$))'
    [ -z "${SDD_SKIP_PATTERN:-}" ] || skip_re="($skip_re|${SDD_SKIP_PATTERN})"
    skips=$(printf '%s\n' "$test_diff" | grep -E '^\+' | grep -vE '^\+\+\+ ' | grep -E "$skip_re" || true)
    if [ -n "$skips" ] && [ -z "$subst_ids" ]; then
        err "C-06: test skips added without a substantive spec change:
$skips"
    fi

    newv_ids=$(printf '%s\n' "$delta" | sed -n 's/^NEWV.//p')
    [ "$red_green" -eq 0 ] || red_green_check
}

# run_test <path> <name>: runs SDD_TEST_CMD with {path} and {name} filled in; returns its status.
run_test() {
    cmd=$(printf '%s' "$SDD_TEST_CMD" | awk -v p="$1" -v n="$2" '{
        while ((i = index($0, "{path}")) > 0) $0 = substr($0, 1, i - 1) p substr($0, i + 6)
        while ((i = index($0, "{name}")) > 0) $0 = substr($0, 1, i - 1) n substr($0, i + 6)
        print }')
    sh -c "$cmd" >/dev/null 2>&1
}

# Newly verified criteria: the test passes on HEAD and fails with the PR's non-test code reverted.
red_green_check() {
    [ -n "${SDD_TEST_CMD:-}" ] || { err "--red-green needs SDD_TEST_CMD, e.g. 'pytest {path}::{name}'"; return 0; }
    [ -n "$newv_ids" ] || return 0
    if [ -n "$(git status --porcelain)" ]; then
        err "--red-green needs a clean work tree (it temporarily reverts files)"
        return 0
    fi
    rows=""
    tests=""
    for id in $newv_ids; do
        row=$(printf '%s' "$verified_rows" | awk -F'\t' -v id="$id" '$1 == id' | head -n 1)
        [ -n "$row" ] || continue
        rows="$rows$row
"
        tests="$tests $(printf '%s' "$row" | cut -f2)"
    done
    [ -n "$rows" ] || return 0
    opt_out=$(git log "$base..HEAD" --format=%B | sed -nE 's/.*sdd:existing-behavior +(R-[A-Za-z0-9_.-]+).*/\1/p')

    passed_head=""
    while IFS="$tab" read -r id tpath tname; do
        [ -n "$id" ] || continue
        run_test "$tpath" "$tname" || err "Red-green: $id test $tpath::$tname fails on HEAD"
        passed_head="$passed_head $id"
    done <<EOF
$rows
EOF

    # Revert every non-test file the PR changed, run, then restore HEAD.
    revert=""
    for f in $(git diff --name-only "$base...HEAD"); do
        case "$f" in specs/*|docs/*|changes/*|.github/*|.agents/*|.claude/*|*.md|scripts/sdd-check.sh) continue ;; esac
        case " $tests " in *" $f "*) continue ;; esac
        in_tp=0
        for tp in ${SDD_TEST_PATHS:-}; do case "$f" in "$tp"/*) in_tp=1 ;; esac; done
        [ "$in_tp" -eq 0 ] && revert="$revert $f"
    done
    if [ -z "$revert" ]; then
        warn "Red-green: the PR changes no non-test code, so newly verified criteria were not checked against base"
        return 0
    fi
    trap 'git reset -q --hard HEAD' EXIT INT TERM
    for f in $revert; do
        if git cat-file -e "$base:$f" 2>/dev/null; then git checkout -q "$base" -- "$f"; else git rm -q --cached "$f" && rm -f "$f"; fi
    done
    while IFS="$tab" read -r id tpath tname; do
        [ -n "$id" ] || continue
        if run_test "$tpath" "$tname"; then
            msg="Red-green: $id test $tpath::$tname also passes without this PR's code, so it does not show the change"
            if printf '%s\n' "$opt_out" | grep -qxF "$id"; then warn "$msg (sdd:existing-behavior)"; else err "$msg"; fi
        fi
    done <<EOF
$rows
EOF
    git reset -q --hard HEAD
    trap - EXIT INT TERM
}

while [ $# -gt 0 ]; do
    case "$1" in
        --strict) strict=1; shift ;;
        --diff) base="${2:?--diff needs a base ref}"; shift 2 ;;
        --red-green) red_green=1; shift ;;
        --affected) shift; affected_caps "$@"; exit 0 ;;
        --index) shift; show_index "$@"; exit ;;
        --show) shift; show_reqs "$@"; exit ;;
        --compact)
            shift; tmp=$(mktemp -d)
            for f in "$@"; do
                git show "HEAD:$f" > "$tmp/old" && cp "$f" "$tmp/new" || exit 2
                compact_check "$f" "$tmp/old" "$tmp/new"
            done
            rm -rf "$tmp"
            [ "$fail" -ne 0 ] || echo "OK: every ID, status, test link, number and code value is kept."
            exit "$fail" ;;
        *) echo "usage: sdd-check.sh [--strict] [--diff <base-ref> [--red-green]] | --affected <path>... | --index [<word>...] | --show <ID>... | --compact <spec.md>..." >&2; exit 2 ;;
    esac
done

check_specs
check_paths
check_deps
check_decisions
check_routing
check_commands
check_line_budget AGENTS.md 80 120
check_line_budget specs/INDEX.md 100 150
check_line_budget docs/decisions/INDEX.md 100 150
report_open_changes
[ -z "$base" ] || check_diff

if [ "$fail" -ne 0 ]; then
    exit 1
fi
echo "OK: SDD integrity checks passed."
