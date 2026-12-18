#!/usr/bin/env bash
# Print a SHA-256 digest of the resource changes in a saved plan.
#
# The apply workflow re-plans after the human approval and compares this
# digest with the one from the reviewed plan. If state or config moved in
# between, the digests differ and the apply stops instead of applying
# something nobody looked at.
#
# Usage: terraform show -json tfplan > plan.json && scripts/plan-digest.sh plan.json
set -euo pipefail

plan_json="${1:?usage: plan-digest.sh <plan.json>}"

if [[ ! -r "$plan_json" ]]; then
  echo "plan-digest: cannot read $plan_json" >&2
  exit 2
fi

# Only the parts that describe *what will change* go into the digest. Plan
# metadata (timestamps, terraform version, variable values) is left out so
# two plans of the same change hash the same.
jq -cS '
  [ (.resource_changes // [])[]
    | select(.change.actions != ["no-op"] and .change.actions != ["read"])
    | {
        address,
        actions: .change.actions,
        before: .change.before,
        after: .change.after,
        after_unknown: .change.after_unknown
      }
  ]
  | sort_by(.address)
' "$plan_json" | sha256sum | cut -d' ' -f1
