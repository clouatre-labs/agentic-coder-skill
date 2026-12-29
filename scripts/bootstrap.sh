#!/usr/bin/env bash
# bootstrap.sh - Idempotent repo setup for repos created from clouatre-labs/template-repo.
# Run from within the cloned repo: bash scripts/bootstrap.sh
# Requires: gh CLI authenticated with repo write access.

set -euo pipefail

REPO=$(gh repo view --json nameWithOwner -q .nameWithOwner 2>/dev/null || echo "")
if [ -z "$REPO" ]; then
  echo "ERROR: could not detect repo. Run this script from within the cloned repository."
  exit 1
fi

echo "Next step: create the branch ruleset."
echo "Run the following command (requires repo admin access):"
echo ""
cat <<EOF
gh api repos/$REPO/rulesets -X POST \
  --input - <<'RULESET'
{
  "name": "main-protection",
  "target": "branch",
  "enforcement": "active",
  "conditions": {
    "ref_name": {
      "include": ["refs/heads/main"],
      "exclude": []
    }
  },
  "bypass_actors": [
    {
      "actor_id": 5,
      "actor_type": "RepositoryRole",
      "bypass_mode": "pull_request"
    }
  ],
  "rules": [
    {"type": "deletion"},
    {"type": "non_fast_forward"},
    {"type": "required_signatures"},
    {
      "type": "commit_message_pattern",
      "parameters": {
        "name": "DCO Sign-off",
        "operator": "contains",
        "pattern": "Signed-off-by:",
        "negate": false
      }
    },
    {
      "type": "pull_request",
      "parameters": {
        "required_approving_review_count": 0,
        "require_code_owner_review": true,
        "dismiss_stale_reviews_on_push": false,
        "require_last_push_approval": false,
        "allowed_merge_methods": ["squash"]
      }
    },
    {
      "type": "required_status_checks",
      "parameters": {
        "strict_required_status_checks_policy": true,
        "required_status_checks": [
          {"context": "CI Result", "integration_id": null},
          {"context": "Security Result", "integration_id": null},
          {"context": "Lint markdown", "integration_id": null}
        ]
      }
    }
  ]
}
RULESET
EOF