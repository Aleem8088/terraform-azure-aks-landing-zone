#!/usr/bin/env bash
# Create the Azure Storage account that holds Terraform state for this repo.
#
# This is the one piece that cannot live in the stacks themselves (chicken and
# egg), so it is a small, idempotent az CLI script instead. Running it twice
# is safe: every step either creates or updates in place.
#
# What it sets up:
#   - resource group + StorageV2 account (ZRS), TLS 1.2, HTTPS only
#   - shared key access OFF: Terraform authenticates with Entra ID
#   - blob public access OFF
#   - blob versioning + 30-day soft delete for blobs and containers
#   - a CanNotDelete lock on the account
#   - a private 'tfstate' container
#   - Storage Blob Data Contributor on the container for the caller and,
#     optionally, for CI identities (--grant <principal-object-id>, repeatable)
#
# Usage:
#   scripts/bootstrap-state.sh -g rg-tfstate -a sttfstate1234 -l westeurope \
#       [-c tfstate] [-s <subscription-id>] [--grant <object-id>]... [--dry-run]
#
# --dry-run prints the az commands instead of running them (no login needed).
set -euo pipefail

resource_group=""
account=""
location=""
container="tfstate"
subscription=""
dry_run=false
grants=()

usage() {
  sed -n '2,25p' "$0" | sed 's/^# \{0,1\}//'
  exit "${1:-0}"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -g|--resource-group) resource_group="${2:?}"; shift 2 ;;
    -a|--account)        account="${2:?}"; shift 2 ;;
    -l|--location)       location="${2:?}"; shift 2 ;;
    -c|--container)      container="${2:?}"; shift 2 ;;
    -s|--subscription)   subscription="${2:?}"; shift 2 ;;
    --grant)             grants+=("${2:?}"); shift 2 ;;
    --dry-run)           dry_run=true; shift ;;
    -h|--help)           usage 0 ;;
    *) echo "unknown argument: $1" >&2; usage 2 ;;
  esac
done

die() { echo "bootstrap-state: $*" >&2; exit 2; }

[[ -n "$resource_group" && -n "$account" && -n "$location" ]] || die "-g, -a and -l are required (see --help)"
[[ "$resource_group" =~ ^[-a-zA-Z0-9._()]{1,90}$ ]] || die "invalid resource group name: $resource_group"
[[ "$account" =~ ^[a-z0-9]{3,24}$ ]] || die "storage account names are 3-24 lower-case letters and digits: $account"
[[ "$location" =~ ^[a-z0-9]+$ ]] || die "location must be a short region name such as westeurope: $location"
[[ "$container" =~ ^[a-z0-9]([a-z0-9-]{1,61}[a-z0-9])?$ ]] || die "invalid container name: $container"
guid='^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
[[ -z "$subscription" || "$subscription" =~ $guid ]] || die "subscription must be a GUID"
for g in "${grants[@]}"; do
  [[ "$g" =~ $guid ]] || die "--grant expects a principal object ID (GUID): $g"
done

run() {
  if $dry_run; then
    printf '+'
    printf ' %q' "$@"
    printf '\n'
  else
    "$@"
  fi
}

if ! $dry_run; then
  command -v az > /dev/null || die "Azure CLI (az) not found"
  az account show > /dev/null 2>&1 || die "run 'az login' first"
fi

if [[ -n "$subscription" ]]; then
  run az account set --subscription "$subscription"
fi

if $dry_run; then
  subscription_id="${subscription:-<current-subscription>}"
  caller_id="<signed-in-principal>"
else
  subscription_id="$(az account show --query id -o tsv)"
  caller_id="$(az ad signed-in-user show --query id -o tsv 2> /dev/null || true)"
fi

echo "==> resource group $resource_group ($location)" >&2
run az group create --name "$resource_group" --location "$location" \
  --tags purpose=terraform-state managed-by=bootstrap-state.sh --output none

echo "==> storage account $account" >&2
run az storage account create \
  --name "$account" \
  --resource-group "$resource_group" \
  --location "$location" \
  --sku Standard_ZRS \
  --kind StorageV2 \
  --min-tls-version TLS1_2 \
  --https-only true \
  --allow-blob-public-access false \
  --allow-shared-key-access false \
  --default-to-oauth-authentication true \
  --tags purpose=terraform-state \
  --output none

echo "==> versioning and soft delete" >&2
run az storage account blob-service-properties update \
  --account-name "$account" \
  --resource-group "$resource_group" \
  --enable-versioning true \
  --enable-delete-retention true --delete-retention-days 30 \
  --enable-container-delete-retention true --container-delete-retention-days 30 \
  --output none

scope="/subscriptions/${subscription_id}/resourceGroups/${resource_group}/providers/Microsoft.Storage/storageAccounts/${account}/blobServices/default/containers/${container}"

assign() {
  local principal="$1" type="$2"
  echo "==> Storage Blob Data Contributor for $principal" >&2
  run az role assignment create \
    --assignee-object-id "$principal" \
    --assignee-principal-type "$type" \
    --role "Storage Blob Data Contributor" \
    --scope "$scope" \
    --output none
}

# With shared keys off, even the person bootstrapping needs a data-plane role
# to create the container (--auth-mode login). CI identities only get the
# narrower container-scoped assignment below. Role assignments can take a
# minute or two to propagate; if the container step fails with 403, re-run.
if [[ -n "$caller_id" ]]; then
  echo "==> account-level data access for the signed-in user" >&2
  run az role assignment create \
    --assignee-object-id "$caller_id" \
    --assignee-principal-type User \
    --role "Storage Blob Data Contributor" \
    --scope "/subscriptions/${subscription_id}/resourceGroups/${resource_group}/providers/Microsoft.Storage/storageAccounts/${account}" \
    --output none
fi

echo "==> container $container" >&2
run az storage container create \
  --name "$container" \
  --account-name "$account" \
  --auth-mode login \
  --public-access off \
  --output none

for g in "${grants[@]}"; do
  assign "$g" ServicePrincipal
done

echo "==> delete lock" >&2
run az lock create \
  --name do-not-delete-tfstate \
  --lock-type CanNotDelete \
  --resource-group "$resource_group" \
  --resource "$account" \
  --resource-type Microsoft.Storage/storageAccounts \
  --notes "Holds Terraform state for terraform-azure-aks-landing-zone" \
  --output none

cat << EOF

# backend.hcl (copy into envs/dev and envs/prod; it is git-ignored)
resource_group_name  = "${resource_group}"
storage_account_name = "${account}"
container_name       = "${container}"
EOF
