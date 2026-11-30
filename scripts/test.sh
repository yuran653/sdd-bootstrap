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
    sh "$root/scripts/bootstrap.sh" "$d" >/dev/null
    cd "$d"
    for f in AGENTS.md docs/architecture.md docs/constitution.md .github/workflows/sdd-check.yml; do
        sed -e 's/{{PROJECT_NAME}}/demo/; s/{{PROJECT_PURPOSE}}/Demo./; s/{{STACK}}/sh/' \
            -e 's/{{CMD_BUILD}}/true/; s/{{CMD_LINT}}/true/; s/{{CMD_TYPECHECK}}/true/; s/{{CMD_TEST}}/sh tests\/run.sh/' \
            "$f" > "$f.tmp" && mv "$f.tmp" "$f"
    done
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
sed 's/\[untested: needs clock control\]/[drift: times out after 60 min]/' specs/auth/spec.md > s && mv s specs/auth/spec.md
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

echo "passed: $passed, failed: $failed"
[ "$failed" -eq 0 ]
