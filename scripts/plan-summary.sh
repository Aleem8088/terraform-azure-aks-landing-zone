#!/usr/bin/env bash
# Render a short markdown summary of a saved plan for the job summary.
#
# It prints counts and resource addresses only, never attribute values: on a
# public repository the job summary is public, and plan values can include
# subscription IDs, IP ranges and other things I would rather not publish.
#
# Usage: scripts/plan-summary.sh plan.json <environment-name>
set -euo pipefail

plan_json="${1:?usage: plan-summary.sh <plan.json> <environment>}"
env_name="${2:?usage: plan-summary.sh <plan.json> <environment>}"
max_lines="${PLAN_SUMMARY_MAX_LINES:-200}"

if [[ ! "$env_name" =~ ^[a-z0-9-]{1,32}$ ]]; then
  echo "plan-summary: environment name must match ^[a-z0-9-]{1,32}$" >&2
  exit 2
fi

count() {
  jq --argjson want "$1" '[(.resource_changes // [])[] | select(.change.actions == $want)] | length' "$plan_json"
}

creates=$(count '["create"]')
updates=$(count '["update"]')
deletes=$(count '["delete"]')
replaces=$(( $(count '["delete","create"]') + $(count '["create","delete"]') ))
total=$(( creates + updates + deletes + replaces ))

echo "### Terraform plan: ${env_name}"
echo
echo "| create | update | replace | delete |"
echo "|---:|---:|---:|---:|"
echo "| ${creates} | ${updates} | ${replaces} | ${deletes} |"
echo

if [[ "$total" -eq 0 ]]; then
  echo "No changes."
  exit 0
fi

echo "<details><summary>${total} resource change(s)</summary>"
echo
jq -r '
  (.resource_changes // [])[]
  | select(.change.actions != ["no-op"] and .change.actions != ["read"])
  | "- `\(.address)`: \(.change.actions | join(" then "))"
' "$plan_json" | head -n "$max_lines"
if [[ "$total" -gt "$max_lines" ]]; then
  echo "- ... $(( total - max_lines )) more"
fi
echo
echo "</details>"
