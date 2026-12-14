#!/bin/sh
# End-to-end test of the GitHub CI template: bootstraps a repository, opens a pull-request
# branch against a local "origin", and runs every `run:` step of the generated
# .github/workflows/sdd-check.yml in order, as the runner would.
#   1. A well-formed PR (new verified criterion, its test, its code) passes every step.
#   2. A PR that drops a test's criterion citation fails the SDD step.
#   3. A PR whose new test passes without its code fails the red-green step.
# E2E_SKIP_DOCKER=1 skips steps that need Docker (the gitleaks scan).
# Usage: sh scripts/e2e.sh

set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export SDD_NO_SECRET_SCAN=1

# steps <workflow> <dir>: writes each run step to <dir>/NN.sh and its name to <dir>/NN.name.
steps() {
    mkdir -p "$2"
    awk -v dir="$2" '
        function flush() { if (inrun) { n++; f = sprintf("%s/%02d", dir, n); printf "%s\n", buf > (f ".sh"); print name > (f ".name"); close(f ".sh"); close(f ".name") } inrun = 0 }
        /^      - (name|uses):/ { flush(); name = $0; sub(/^      - (name|uses): */, "", name); next }
        /^        run: [|>]/ { flush(); mode = substr($0, index($0, "run: ") + 5, 1); inrun = 1; buf = ""; next }
        /^        run: / { flush(); buf = $0; sub(/^        run: /, "", buf); inrun = 1; flush(); next }
        inrun && /^          / { l = substr($0, 11); buf = (buf == "" ? l : buf (mode == "|" ? "\n" : " ") l); next }
        inrun { flush() }
        END { flush() }' "$1"
}

# run_steps <label> <"pass" | name of the step expected to fail>
run_steps() {
    rm -rf "$work/steps" && steps .github/workflows/sdd-check.yml "$work/steps"
    for s in "$work"/steps/*.sh; do
        name=$(cat "${s%.sh}.name")
        if [ "${E2E_SKIP_DOCKER:-}" = "1" ] && grep -q 'docker ' "$s"; then
            echo "  skip  $name (E2E_SKIP_DOCKER)"
            continue
        fi
        if EVENT=pull_request BASE_REF=main GITHUB_ACTIONS=true SDD_TEST_CMD='sh {path} {name}' sh "$s" >"$work/out" 2>&1; then
            echo "  pass  $name"
        else
            echo "  FAIL  $name"
            sed 's/^/        /' "$work/out"
            if [ "$name" = "$2" ]; then
                echo "ok - $1 (failed at '$name' as expected)"
                return 0
            fi
            echo "not ok - $1"
            return 1
        fi
    done
    if [ "$2" = "pass" ]; then echo "ok - $1"; else echo "not ok - $1 (expected '$2' to fail)"; return 1; fi
}

repo="$work/demo"
mkdir -p "$repo" && cd "$repo"
sh "$root/scripts/bootstrap.sh" --set PROJECT_NAME=demo --set PROJECT_PURPOSE=Demo. --set STACK=sh \
    --set CMD_BUILD=true --set CMD_LINT=true --set CMD_TYPECHECK= --set 'CMD_TEST=sh tests/run.sh' \
    --set 'CMD_TEST_ONE=sh {path} {name}' . >/dev/null
mkdir -p specs/auth src/auth tests
echo '| `auth` | `specs/auth/spec.md` | `src/auth/` | Login |' >> specs/INDEX.md
echo 'login() { :; }' > src/auth/login.sh
printf '%s\n' '# Capability: auth' '' '### R-auth-01: Login' '' 'Index: login' '' 'Valid users log in.' '' \
    '- **R-auth-01.a** [verified] WHEN valid credentials THEN a session starts.' \
    '  Test: `tests/login_test.sh::test_login`' > specs/auth/spec.md
printf '%s\n' "test_login() { grep -q 'login()' src/auth/login.sh; } # R-auth-01.a" '"$1"' > tests/login_test.sh
printf '%s\n' 'set -e' 'for f in tests/*_test.sh; do for t in $(sed -nE "s/^(test_[a-z_]+)\(\).*/\1/p" "$f"); do sh "$f" "$t"; done; done' > tests/run.sh
sh "$root/scripts/check.sh" . >/dev/null
git add -A && git commit -qm base
git init -q --bare "$work/origin.git" && git remote add origin "$work/origin.git" && git push -q origin main

# 1. Well-formed behavior change.
git checkout -qb add-logout
printf '%s\n' '' '### R-auth-02: Logout' '' 'Index: logout' '' 'Users can end their session.' '' \
    '- **R-auth-02.a** [verified] WHEN a user logs out THEN the session ends.' \
    '  Test: `tests/logout_test.sh::test_logout`' >> specs/auth/spec.md
printf '%s\n' "test_logout() { grep -q 'logout()' src/auth/login.sh; } # R-auth-02.a" '"$1"' > tests/logout_test.sh
echo 'logout() { :; }' >> src/auth/login.sh
git add -A && git commit -qm 'sdd:light add-logout: users can log out'
git fetch -q origin
run_steps "well-formed PR passes every template step" pass

# 2. Test weakening.
git checkout -q main && git checkout -qb weaken
printf '%s\n' "test_login() { grep -q 'login()' src/auth/login.sh; }" '"$1"' > tests/login_test.sh
git commit -qam 'tidy test'
run_steps "PR dropping a criterion citation fails the SDD step" "SDD integrity check"

# 3. Vacuous test.
git checkout -q main && git checkout -qb vacuous
printf '%s\n' '' '### R-auth-02: Logout' '' 'Index: logout' '' 'Users can end their session.' '' \
    '- **R-auth-02.a** [verified] WHEN a user logs out THEN the session ends.' \
    '  Test: `tests/logout_test.sh::test_logout`' >> specs/auth/spec.md
printf '%s\n' "test_logout() { true; } # R-auth-02.a" '"$1"' > tests/logout_test.sh
echo 'logout() { :; }' >> src/auth/login.sh
git add -A && git commit -qm 'sdd:light add-logout: users can log out'
run_steps "PR with a test that passes without its code fails red-green" "Red-green check of newly verified criteria"

# 4. check.sh's bootstrap-time secret scan (needs Docker or gitleaks).
if [ "${E2E_SKIP_DOCKER:-}" != "1" ]; then
    git checkout -q main
    out=$(SDD_NO_SECRET_SCAN= sh "$root/scripts/check.sh" . 2>&1 | grep 'Secret scan' || true)
    echo "  $out"
    case "$out" in *"no findings"*) echo "ok - check.sh secret pre-scan runs" ;; *) echo "not ok - check.sh secret pre-scan runs"; exit 1 ;; esac
fi
