#!/bin/sh
# C-02: protects a GitHub branch so it changes only through pull requests with one approving
# review and a passing "sdd-integrity" check, then marks C-02 enforced in docs/constitution.md.
# Needs the gh CLI, signed in with admin rights on the repository. A human runs this once.
# GitLab: protect the branch (no direct push), enable "Pipelines must succeed" and require one
# approval in the project settings, then edit the C-02 row by hand.
# Usage: sh scripts/protect-branch.sh [--dry-run] [branch]   (default branch: main)

set -eu

dry_run=0
if [ "${1:-}" = "--dry-run" ]; then
    dry_run=1
    shift
fi
branch=${1:-main}

payload='{
  "required_status_checks": { "strict": true, "contexts": ["sdd-integrity"] },
  "enforce_admins": true,
  "required_pull_request_reviews": { "required_approving_review_count": 1 },
  "restrictions": null
}'

if [ "$dry_run" -eq 1 ]; then
    echo "would run: gh api -X PUT repos/{owner}/{repo}/branches/$branch/protection --input -"
    echo "$payload"
    exit 0
fi

command -v gh >/dev/null 2>&1 || { echo "error: the gh CLI is required" >&2; exit 1; }
printf '%s\n' "$payload" | gh api -X PUT "repos/{owner}/{repo}/branches/$branch/protection" --input - >/dev/null
echo "Protected $branch: pull request, 1 approving review, passing sdd-integrity."

c=docs/constitution.md
if [ -f "$c" ] && grep -q '^| C-02 |.*| discipline-only |$' "$c"; then
    sed "s#^\(| C-02 | [^|]*|\) [^|]* | discipline-only |\$#\1 GitHub branch protection (\`scripts/protect-branch.sh\`: PR, 1 review, \`sdd-integrity\` passing) | enforced |#" "$c" > "$c.tmp"
    cat "$c.tmp" > "$c" && rm -f "$c.tmp"
    echo "Marked C-02 enforced in $c."
fi
