#!/bin/sh
# Self-test for the bootstrap: builds fixture repositories and asserts the exit codes of
# scripts/check.sh and assets/project/scripts/sdd-check.sh.
# Usage: sh scripts/test.sh   (run it with dash and bash to cover both shells)

set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
unset GITHUB_ACTIONS || true
export SDD_NO_SECRET_SCAN=1   # check.sh would otherwise pull the gitleaks image

passed=0
failed=0

# expect <exit code> <name> <command...>: runs the command in the current fixture.
expect() {
    want=$1 name=$2
    shift 2
    set +e
    out=$("$@" 2>&1)
    got=$?
    set -e
    if [ "$got" -eq "$want" ]; then
        passed=$((passed + 1))
    else
        failed=$((failed + 1))
        echo "not ok - $name (exit $got, want $want)"
        echo "$out" | sed 's/^/    /'
    fi
}

# expect_out <pattern> <name> <command...>: output must contain the pattern.
expect_out() {
    pat=$1 name=$2
    shift 2
    out=$("$@" 2>&1 || true)
    if printf '%s\n' "$out" | grep -qF -- "$pat"; then
        passed=$((passed + 1))
    else
        failed=$((failed + 1))
        echo "not ok - $name (missing '$pat')"
        echo "$out" | sed 's/^/    /'
    fi
}

# fixture: fresh bootstrapped repo with placeholders filled, committed on main.
fixture() {
    d="$work/$1"
    mkdir -p "$d"
    sh "$root/scripts/bootstrap.sh" --set PROJECT_NAME=demo --set PROJECT_PURPOSE=Demo. --set STACK=sh \
        --set CMD_BUILD=true --set CMD_LINT=true --set CMD_TYPECHECK= --set 'CMD_TEST=sh tests/run.sh' \
        --set 'CMD_TEST_ONE=sh {path} {name}' "$d" >/dev/null
    cd "$d"
    mkdir -p specs/auth tests src/auth
    echo '| `auth` | `specs/auth/spec.md` | `src/auth/` | Login |' >> specs/INDEX.md
    echo 'login() { :; }' > src/auth/login.sh
    cat > specs/auth/spec.md <<'EOF'
# Capability: auth

### R-auth-01: Login

Valid users log in. See also R-auth-01.a in prose.

- **R-auth-01.a** [verified] WHEN valid credentials THEN a session starts.
  Test: `tests/auth_test.sh::test_login_starts_session`
- **R-auth-01.b** [untested: needs clock control] WHEN idle 30 min THEN the session ends.
  Test: none
EOF
    printf 'test_login_starts_session() { :; } # R-auth-01.a\n' > tests/auth_test.sh
    git init -q -b main . && git add -A && git commit -qm base
}

# --- check.sh and baseline
fixture base
expect 0 "fresh filled fixture passes check.sh" sh "$root/scripts/check.sh" .
expect 0 "fixture passes --strict" sh scripts/sdd-check.sh --strict
expect_out "auth" "--affected maps a file to its capability" sh scripts/sdd-check.sh --affected src/auth/login.sh
sed 's/sh tests\/run.sh/sh tests\/other.sh/' .github/workflows/sdd-check.yml > w && mv w .github/workflows/sdd-check.yml
expect 1 "check.sh fails when an AGENTS.md command is missing from CI" sh "$root/scripts/check.sh" .

# --- static checks
fixture missing-test
sed 's#tests/auth_test.sh::#tests/nope.sh::#' specs/auth/spec.md > s && mv s specs/auth/spec.md
expect 1 "verified criterion with a missing test file fails (exit code propagates)" sh scripts/sdd-check.sh

fixture wrong-name
sed 's#::test_login_starts_session#::test_renamed#' specs/auth/spec.md > s && mv s specs/auth/spec.md
expect 1 "verified criterion naming a test absent from the file fails" sh scripts/sdd-check.sh

fixture no-status
printf -- '- **R-auth-01.c** WHEN x THEN y.\n' >> specs/auth/spec.md
expect 1 "criterion without a status tag fails" sh scripts/sdd-check.sh

fixture dup
printf -- '- **R-auth-01.a** [untested: dup] WHEN x THEN y.\n' >> specs/auth/spec.md
expect 1 "criterion ID defined twice fails" sh scripts/sdd-check.sh

fixture substring
sed 's/^| `auth` |/| `oauth` |/' specs/INDEX.md > i && mv i specs/INDEX.md
expect 1 "INDEX row 'oauth' does not count as 'auth'" sh scripts/sdd-check.sh

fixture drift
sed 's/\[untested: needs clock control\]/[drift: 2026-01-01 times out after 60 min]/' specs/auth/spec.md > s && mv s specs/auth/spec.md
expect 0 "existing drift does not fail --strict" sh scripts/sdd-check.sh --strict

fixture stale-path
sed 's#`src/auth/`#`src/gone/`#' specs/INDEX.md > i && mv i specs/INDEX.md
expect 0 "stale code path only warns without --strict" sh scripts/sdd-check.sh
expect 1 "stale code path fails with --strict" sh scripts/sdd-check.sh --strict

fixture budget
i=0; while [ $i -lt 130 ]; do echo "x" >> AGENTS.md; i=$((i + 1)); done
expect 1 "AGENTS.md over strict budget fails --strict" sh scripts/sdd-check.sh --strict

# --- --diff checks (pull request against main)
fixture move-test
git checkout -qb pr
mkdir -p tests/auth && git mv tests/auth_test.sh tests/auth/login_test.sh
sed 's#tests/auth_test.sh#tests/auth/login_test.sh#' specs/auth/spec.md > s && mv s specs/auth/spec.md
git commit -qam move
expect 0 "moving a test is not weakening" sh scripts/sdd-check.sh --strict --diff main

fixture drop-ref
git checkout -qb pr
echo 'test_login_starts_session() { :; }' > tests/auth_test.sh
echo 'x' > src/auth/other.sh
git add -A && git commit -qm drop
expect 1 "removing a criterion citation without a spec change fails" sh scripts/sdd-check.sh --diff main

fixture add-skip
git checkout -qb pr
printf 'it.skip("login", () => {})\n' > tests/login.test.js
git add -A && git commit -qm skip
expect 1 "adding a test skip without a spec change fails" sh scripts/sdd-check.sh --diff main

fixture open-change-code
git checkout -qb pr
mkdir -p changes/add-logout && printf -- '- **Current step:** implementing\n' > changes/add-logout/change.md
echo 'logout() { :; }' > src/auth/logout.sh
git add -A && git commit -qm wip
expect 1 "code merging with an unarchived change fails" sh scripts/sdd-check.sh --diff main
expect_out "current step: implementing" "open change shows its Handoff step" sh scripts/sdd-check.sh

fixture proposal-only
git checkout -qb pr
mkdir -p changes/add-logout && printf -- '- **Current step:** proposal\n' > changes/add-logout/change.md
git add -A && git commit -qm proposal
expect 0 "proposal-only PR passes --strict --diff" sh scripts/sdd-check.sh --strict --diff main

fixture unmapped-code
git checkout -qb pr
echo 'x' >> src/auth/login.sh && git commit -qam code
expect_out "Capabilities touched: auth" "code-only PR warning names the capability" sh scripts/sdd-check.sh --diff main

# --- v5: status-only downgrade no longer licenses dropping a test
fixture downgrade
git checkout -qb pr
sed 's/\*\*R-auth-01.a\*\* \[verified\]/**R-auth-01.a** [untested: flaky]/' specs/auth/spec.md > s && mv s specs/auth/spec.md
echo 'test_login_starts_session() { :; }' > tests/auth_test.sh
git commit -qam downgrade
expect 1 "status-only downgrade does not license dropping a citation" sh scripts/sdd-check.sh --diff main
expect_out "downgraded" "status-only downgrade is reported" sh scripts/sdd-check.sh --diff main

fixture remove-criterion
git checkout -qb pr
grep -v 'R-auth-01.a\*\*\|auth_test.sh::' specs/auth/spec.md > s && mv s specs/auth/spec.md
echo 'test_login_starts_session() { :; }' > tests/auth_test.sh
git commit -qam remove
expect 0 "removing the criterion licenses dropping its citation" sh scripts/sdd-check.sh --diff main

fixture skip-status-only
git checkout -qb pr
sed 's/\[untested: needs clock control\]/[drift: 2026-01-01 wrong timeout]/' specs/auth/spec.md > s && mv s specs/auth/spec.md
printf '@Disabled\nvoid t() {}\n' > tests/T.java
git add -A && git commit -qm skip
expect 1 "a status-only spec edit does not license a skip" sh scripts/sdd-check.sh --diff main

fixture skip-reworded
git checkout -qb pr
sed 's/WHEN idle 30 min/WHEN idle 15 min/' specs/auth/spec.md > s && mv s specs/auth/spec.md
printf '@Disabled\nvoid t() {}\n' > tests/T.java
git add -A && git commit -qm skip
expect 0 "a reworded criterion licenses a skip" sh scripts/sdd-check.sh --diff main

fixture light-commit
git checkout -qb pr
printf -- '- **R-auth-01.c** [untested: new] WHEN x THEN y.\n' >> specs/auth/spec.md
git commit -qam 'sdd:light add-x: tiny'
out=$(sh scripts/sdd-check.sh --diff main 2>&1 || true)
if printf '%s' "$out" | grep -q 'direct spec edit'; then failed=$((failed + 1)); echo "not ok - sdd:light commit suppresses the spec-edit warning"; else passed=$((passed + 1)); fi

# --- v5: C-05 decision records
fixture adr
cat > docs/decisions/ADR-0001-orm.md <<'EOF'
# ADR-0001: ORM
- Status: accepted
- Supersedes: none

## Do not

None.
EOF
cat > docs/decisions/ADR-0002-raw-sql.md <<'EOF'
# ADR-0002: Raw SQL
- Status: accepted
- Supersedes: ADR-0001

## Do not

- Do not use the ORM for reports: too slow. (ADR-0002)
EOF
printf '| ADR-0001 | ORM | accepted | 2026-01-01 |\n| ADR-0002 | Raw SQL | accepted | 2026-02-01 |\n' >> docs/decisions/INDEX.md
expect_out "ADR-0002 has a 'Do not' line" "ADR Do-not line missing from the index fails" sh scripts/sdd-check.sh
expect_out "does not have 'Status: superseded" "superseded ADR without that status fails" sh scripts/sdd-check.sh
sed 's/^None yet\.$/- Do not use the ORM for reports: too slow. (ADR-0002)/' docs/decisions/INDEX.md > i && mv i docs/decisions/INDEX.md
sed 's/^- Status: accepted$/- Status: superseded by ADR-0002/' docs/decisions/ADR-0001-orm.md > a && mv a docs/decisions/ADR-0001-orm.md
expect 0 "consistent ADRs and index pass" sh scripts/sdd-check.sh --strict

# --- v5: architecture paths and Handoff
fixture arch
sed 's#^| \[TODO-CLARIFY: initial modules\] | | | |$#| auth | `src/auth/` | Login | - |\n| billing | `src/billing/` | Billing | auth |#' docs/architecture.md > a && mv a docs/architecture.md
expect_out "src/billing/" "missing architecture module path is reported" sh scripts/sdd-check.sh
expect 1 "missing architecture module path fails --strict" sh scripts/sdd-check.sh --strict

fixture handoff
mkdir -p changes/add-x
cp .agents/skills/sdd-change/assets/change.md changes/add-x/change.md
expect_out "still the template placeholder" "unfilled Handoff is reported" sh scripts/sdd-check.sh
sed 's/^- \*\*Current step:\*\* .*/- **Current step:** implementing/; s/^- \[ \] Tests cite/- [x] Tests cite/' changes/add-x/change.md > c && mv c changes/add-x/change.md
expect_out "checklist 1/3 done" "Handoff progress is reported" sh scripts/sdd-check.sh

# --- v5: brownfield appends
d="$work/brown" && mkdir -p "$d" && cd "$d"
printf '# Existing\n\nOur rules.\n' > AGENTS.md
printf 'Use pnpm.\n' > CLAUDE.md
printf 'Use Gemini.\n' > GEMINI.md
sh "$root/scripts/bootstrap.sh" . >/dev/null
sh "$root/scripts/bootstrap.sh" . >/dev/null
expect_out "Our rules." "existing AGENTS.md content is kept" cat AGENTS.md
n=$(grep -c 'sdd:begin' AGENTS.md)
if [ "$n" -eq 1 ]; then passed=$((passed + 1)); else failed=$((failed + 1)); echo "not ok - SDD block appended exactly once (got $n)"; fi
n=$(grep -c '^@AGENTS.md$' CLAUDE.md)
if [ "$n" -eq 1 ]; then passed=$((passed + 1)); else failed=$((failed + 1)); echo "not ok - CLAUDE.md imports AGENTS.md exactly once (got $n)"; fi
expect_out "Use pnpm." "existing CLAUDE.md content is kept" cat CLAUDE.md
n=$(grep -c '^@AGENTS.md$' GEMINI.md)
if [ "$n" -eq 1 ]; then passed=$((passed + 1)); else failed=$((failed + 1)); echo "not ok - GEMINI.md imports AGENTS.md exactly once (got $n)"; fi
expect_out "Use Gemini." "existing GEMINI.md content is kept" cat GEMINI.md

# --- v6: --set and --ci
fixture setci
expect 1 "--set with an empty value deletes the line" grep -q "Type-check" AGENTS.md
expect_out "sh tests/run.sh" "--set fills the workflow" cat .github/workflows/sdd-check.yml
expect_out "{path}" "--set keeps braces inside values" cat .github/workflows/sdd-check.yml
d="$work/gitlab" && mkdir -p "$d"
sh "$root/scripts/bootstrap.sh" --ci gitlab --set CI_IMAGE=alpine:3.20 "$d" >/dev/null
if [ -f "$d/.gitlab-ci.yml" ] && [ ! -e "$d/.github" ]; then passed=$((passed + 1)); else failed=$((failed + 1)); echo "not ok - --ci gitlab writes .gitlab-ci.yml only"; fi
d="$work/noci" && mkdir -p "$d"
sh "$root/scripts/bootstrap.sh" --ci none "$d" >/dev/null
if [ ! -e "$d/.gitlab-ci.yml" ] && [ ! -e "$d/.github" ]; then passed=$((passed + 1)); else failed=$((failed + 1)); echo "not ok - --ci none writes no CI file"; fi
cd "$work"
expect_out "protection" "protect-branch.sh --dry-run prints the API call" sh "$root/assets/project/scripts/protect-branch.sh" --dry-run

# --- v6: drift dating
fixture drift-undated
sed 's/\[untested: needs clock control\]/[drift: no date]/' specs/auth/spec.md > s && mv s specs/auth/spec.md
expect 1 "undated drift fails" sh scripts/sdd-check.sh
fixture drift-old
sed 's/\[untested: needs clock control\]/[drift: 2026-01-01 wrong timeout]/' specs/auth/spec.md > s && mv s specs/auth/spec.md
expect_out "R-auth-01.b (59 days)" "drift older than 30 days is reported with its age" env SDD_TODAY=2026-03-01 sh scripts/sdd-check.sh
expect 0 "old drift still does not fail --strict" env SDD_TODAY=2026-03-01 sh scripts/sdd-check.sh --strict

# --- v6: C-04 dependency heuristic
fixture deps
mkdir -p src/billing && echo 'charge() { :; }' > src/billing/charge.sh
sed 's#^| \[TODO-CLARIFY: initial modules\] | | | |$#| auth | `src/auth/` | Login | - |\n| billing | `src/billing/` | Billing | auth |#' docs/architecture.md > a && mv a docs/architecture.md
echo '. src/auth/login.sh' >> src/billing/charge.sh
expect 0 "allowed dependency passes" sh scripts/sdd-check.sh
echo '. src/billing/charge.sh' >> src/auth/login.sh
expect 1 "disallowed dependency (auth -> billing) fails" sh scripts/sdd-check.sh
echo 'from src.billing import charge' > src/auth/py.py
expect_out "src.billing import" "dotted import form is detected" sh scripts/sdd-check.sh
rm src/auth/py.py
sed 's#^\. src/billing/charge.sh$#. src/billing/charge.sh  \# sdd:allow-dep#' src/auth/login.sh > l && mv l src/auth/login.sh
expect 0 "sdd:allow-dep marks a deliberate exception" sh scripts/sdd-check.sh

# --- v6: Handoff freshness
fixture stale-handoff
mkdir -p changes/add-x
printf -- '- **Capability:** `auth`\n- **Current step:** implementing\n' > changes/add-x/change.md
git add -A && git commit -qm change
sleep 1
echo '# more' >> src/auth/login.sh && git commit -qam code
expect_out "committed after its Handoff" "code committed after the Handoff is reported" sh scripts/sdd-check.sh
fixture dirty-handoff
mkdir -p changes/add-x
printf -- '- **Capability:** `auth`\n- **Current step:** implementing\n' > changes/add-x/change.md
git add -A && git commit -qm change
echo '# more' >> src/auth/login.sh
expect_out "uncommitted code edits" "uncommitted code with an unchanged Handoff is reported" sh scripts/sdd-check.sh

# --- v6: sdd:light bounds
fixture light-too-big
git checkout -qb pr
printf -- '\n### R-auth-02: A\n\n- **R-auth-02.a** [untested: new] WHEN a THEN b.\n\n### R-auth-03: B\n\n- **R-auth-03.a** [untested: new] WHEN c THEN d.\n' >> specs/auth/spec.md
git commit -qam 'sdd:light add-ab: two things'
expect 1 "sdd:light touching two requirements fails" sh scripts/sdd-check.sh --diff main

# --- v6: extra skip pattern
fixture skip-custom
git checkout -qb pr
printf 'myskip("x")\n' > tests/x.sh
git add -A && git commit -qm skip
expect 0 "an unknown skip marker passes by default" sh scripts/sdd-check.sh --diff main
expect 1 "SDD_SKIP_PATTERN adds a skip marker" env SDD_SKIP_PATTERN='myskip\(' sh scripts/sdd-check.sh --diff main

# --- v6: red-green
# Test runner: sh <file> <function>. The test file calls the function named by $1.
rg_fixture() {
    fixture "$1"
    git checkout -qb pr
    printf '%s\n' "$2" '"$1"' > tests/logout_test.sh
    printf -- '- **R-auth-01.c** [verified] WHEN logout THEN the session ends.\n  Test: `tests/logout_test.sh::test_logout`\n' >> specs/auth/spec.md
    echo 'logout() { :; }' >> src/auth/login.sh
    git add -A && git commit -qm "${3:-add logout}"
}
rg_fixture rg-good "test_logout() { grep -q 'logout()' src/auth/login.sh; } # R-auth-01.c"
expect 0 "red-green: test fails on base code and passes on HEAD" env SDD_TEST_CMD='sh {path} {name}' sh scripts/sdd-check.sh --diff main --red-green
expect_out "logout()" "red-green restores HEAD afterwards" cat src/auth/login.sh
rg_fixture rg-vacuous "test_logout() { true; } # R-auth-01.c"
expect 1 "red-green: a test that passes without the change fails the check" env SDD_TEST_CMD='sh {path} {name}' sh scripts/sdd-check.sh --diff main --red-green
rg_fixture rg-optout "test_logout() { true; } # R-auth-01.c" "add logout

sdd:existing-behavior R-auth-01.c"
expect 0 "red-green: sdd:existing-behavior downgrades to a warning" env SDD_TEST_CMD='sh {path} {name}' sh scripts/sdd-check.sh --diff main --red-green
rg_fixture rg-dirty "test_logout() { grep -q 'logout()' src/auth/login.sh; } # R-auth-01.c"
echo x > untracked-change.txt && git add untracked-change.txt
expect 1 "red-green refuses a dirty work tree" env SDD_TEST_CMD='sh {path} {name}' sh scripts/sdd-check.sh --diff main --red-green

# --- v7: C-07 model routing
R=.agents/skills/model-routing/SKILL.md
# edit_routing <sed script>: applies it to the routing file of the current fixture.
edit_routing() { sed "$1" "$R" > r && mv r "$R"; }
fixture routing-ok
expect 0 "fresh bootstrap passes the routing check" sh scripts/sdd-check.sh --strict
fixture routing-missing
rm "$R"
expect 1 "missing routing file fails" sh scripts/sdd-check.sh
fixture routing-undated
edit_routing '/^Models as of:/d'
expect 1 "routing file without 'Models as of' fails" sh scripts/sdd-check.sh
fixture routing-old
edit_routing 's/^Models as of: .*/Models as of: 2020-01-01/'
expect 0 "old routing date only warns" sh scripts/sdd-check.sh --strict
expect_out "days old" "old routing date is reported" sh scripts/sdd-check.sh
fixture routing-pool
edit_routing '/^| OpenCode | OpenCode/d'
expect 1 "pools table without an OpenCode row fails" sh scripts/sdd-check.sh
fixture routing-pool-free
edit_routing '/^| OpenCode (free) | OpenCode/d'
expect 1 "pools table without an OpenCode (free) row fails" sh scripts/sdd-check.sh
fixture routing-free-paid
edit_routing 's/^\(| T7 |.*| \)`opencode\/subq-savant-1.4-free` \[low\] |$/\1`openrouter\/z-ai\/glm-5.3-flash` [low] |/'
expect 1 "a paid ID in the OpenCode (free) column fails" sh scripts/sdd-check.sh
expect_out "row T7, OpenCode (free) column: \`openrouter/z-ai/glm-5.3-flash\` is not a free model" "paid token in the free column is reported" sh scripts/sdd-check.sh
fixture routing-tier
edit_routing '/^| T7 |/d'
expect 1 "model table without a T7 row fails" sh scripts/sdd-check.sh
fixture routing-noid
edit_routing 's/^| T5 | `claude-haiku-5-5` \[low\] |/| T5 | Haiku |/'
expect 1 "model table cell without a backticked ID fails" sh scripts/sdd-check.sh
fixture routing-header
edit_routing 's/^| Tier | Anthropic | Antigravity | OpenCode | OpenCode (free) |$/| Tier | Claude | Gemini | Other | Free |/'
expect 1 "missing model table header fails" sh scripts/sdd-check.sh
fixture routing-cross
edit_routing 's/^| T5 | `claude-haiku-5-5` \[low\] | `gemini-4-hydrogen`/| T5 | `claude-haiku-5-5` [low] | `claude-haiku-5-5`/'
expect 1 "a Claude ID in the Antigravity column fails" sh scripts/sdd-check.sh
expect_out "row T5, Antigravity column: \`claude-haiku-5-5\`" "cross-pool token is reported with its row" sh scripts/sdd-check.sh
fixture routing-orch
edit_routing 's/`gemini-4-neon` \[high\] |/`gemini-pro-orchestrator-ARGON` [high] |/'
expect 1 "an Orchestrator or Argon ID fails" sh scripts/sdd-check.sh
fixture routing-agents
grep -vF "$R" AGENTS.md > a && mv a AGENTS.md
expect 1 "AGENTS.md without the routing path fails" sh scripts/sdd-check.sh

echo "passed: $passed, failed: $failed"
[ "$failed" -eq 0 ]
