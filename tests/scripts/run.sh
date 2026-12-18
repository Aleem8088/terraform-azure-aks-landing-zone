#!/usr/bin/env bash
# Tests for the helper scripts in scripts/. Needs bash, jq and sha256sum.
# Run from the repo root: tests/scripts/run.sh
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$here/../.." && pwd)"
fixtures="$here/fixtures"
failures=0
passes=0

check() {
  local name="$1"; shift
  if "$@"; then
    passes=$((passes + 1)); echo "ok   - $name"
  else
    failures=$((failures + 1)); echo "FAIL - $name"
  fi
}

digest() { "$root/scripts/plan-digest.sh" "$1"; }

# plan-digest.sh
a="$(digest "$fixtures/plan-a.json")"
a_reordered="$(digest "$fixtures/plan-a-reordered.json")"
b="$(digest "$fixtures/plan-b.json")"
empty="$(digest "$fixtures/plan-empty.json")"

is_sha256() { [[ "$1" =~ ^[0-9a-f]{64}$ ]]; }

check "digest is a sha256 hex string" is_sha256 "$a"
check "digest ignores key order, resource order, metadata and no-op resources" test "$a" = "$a_reordered"
check "digest changes when a planned value changes" test "$a" != "$b"
check "plan without changes still hashes" is_sha256 "$empty"
check "empty plan hashes differently" test "$empty" != "$a"
check "digest fails on a missing file" bash -c "! '$root/scripts/plan-digest.sh' /nonexistent.json 2>/dev/null"

# plan-summary.sh
summary="$("$root/scripts/plan-summary.sh" "$fixtures/plan-a.json" prod)"
check "summary has a heading" grep -q '^### Terraform plan: prod$' <<< "$summary"
check "summary counts 1 create, 1 update, 1 replace, 1 delete" grep -q '^| 1 | 1 | 1 | 1 |$' <<< "$summary"
check "summary lists addresses" grep -q 'module.aks.azurerm_kubernetes_cluster.this' <<< "$summary"
check "summary omits no-op resources" bash -c "! grep -q 'azurerm_resource_group.untouched' <<< \"\$1\"" _ "$summary"
check "summary never prints attribute values" bash -c "! grep -q '10.20.0.0' <<< \"\$1\"" _ "$summary"

empty_summary="$("$root/scripts/plan-summary.sh" "$fixtures/plan-empty.json" dev)"
check "empty plan says no changes" grep -q '^No changes.$' <<< "$empty_summary"
check "summary rejects odd environment names" bash -c "! '$root/scripts/plan-summary.sh' '$fixtures/plan-a.json' 'prod;rm -rf' 2>/dev/null"

# bootstrap-state.sh (dry run, no Azure needed)
dry="$("$root/scripts/bootstrap-state.sh" -g rg-tfstate -a sttfstate001 -l westeurope \
  -s 00000000-0000-0000-0000-000000000000 --grant 11111111-1111-1111-1111-111111111111 --dry-run 2>/dev/null)"
check "bootstrap disables shared keys" grep -q -- '--allow-shared-key-access false' <<< "$dry"
check "bootstrap disables public blob access" grep -q -- '--allow-blob-public-access false' <<< "$dry"
check "bootstrap enables versioning" grep -q -- '--enable-versioning true' <<< "$dry"
check "bootstrap locks the account" grep -q 'az lock create' <<< "$dry"
check "bootstrap grants CI identity on the container only" grep -q -- 'containers/tfstate' <<< "$dry"
check "bootstrap prints backend.hcl" grep -q '^storage_account_name = "sttfstate001"$' <<< "$dry"
check "bootstrap rejects bad account names" bash -c "! '$root/scripts/bootstrap-state.sh' -g rg -a 'Bad_Name' -l westeurope --dry-run 2>/dev/null"
check "bootstrap rejects non-GUID grants" bash -c "! '$root/scripts/bootstrap-state.sh' -g rg -a sttfstate001 -l westeurope --grant someone --dry-run 2>/dev/null"

echo
echo "$passes passed, $failures failed"
[[ "$failures" -eq 0 ]]
