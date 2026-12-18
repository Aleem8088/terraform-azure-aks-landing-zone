# Bootstrapping the state storage

Terraform state has to live somewhere before Terraform can manage anything, so the storage account is created once by [`scripts/bootstrap-state.sh`](../scripts/bootstrap-state.sh) with the Azure CLI, not by the stacks themselves.

## What you get

| Setting | Value | Why |
|---|---|---|
| Redundancy | Standard_ZRS | state survives a zone outage |
| Shared key access | **disabled** | no account keys to leak; Terraform uses Entra ID (`use_azuread_auth = true`) |
| Blob public access | disabled | |
| TLS | 1.2 minimum, HTTPS only | |
| Blob versioning | on | every state write keeps the previous version, so a bad apply can be rolled back by restoring a version |
| Soft delete | 30 days for blobs and containers | protects against `az storage blob delete` mistakes |
| Resource lock | CanNotDelete on the account | protects against deleting the whole thing |
| Data access | Storage Blob Data Contributor | for you (account scope) and for each CI identity you pass with `--grant` (container scope only) |

State locking uses blob leases, which the azurerm backend handles on its own.

## Steps

```bash
az login
# Optional: see exactly what will run, without touching Azure
scripts/bootstrap-state.sh -g rg-tfstate -a sttfstate$RANDOM -l westeurope --dry-run

scripts/bootstrap-state.sh \
  -g rg-tfstate \
  -a <globally-unique-name, 3-24 lower-case letters/digits> \
  -l westeurope \
  -s <subscription-id> \
  --grant <object-id-of-dev-plan-identity> \
  --grant <object-id-of-dev-apply-identity> \
  --grant <object-id-of-prod-plan-identity> \
  --grant <object-id-of-prod-apply-identity>
```

The script prints a `backend.hcl` block at the end. Save it as `envs/dev/backend.hcl` and `envs/prod/backend.hcl` (both git-ignored), then:

```bash
cd envs/dev
terraform init -backend-config=backend.hcl
```

Each env stack already sets its own `key` (`aks-landing-zone/dev.tfstate`, `aks-landing-zone/prod.tfstate`) in `versions.tf`, so both can share one container. If you want a hard boundary between environments, run the script twice and use one storage account per environment and subscription; the plan identity for dev then cannot even read prod state.

## Running it again

Every command is create-or-update, so re-running is safe, for example to add another `--grant`. If the container step fails with a 403 on the first run, the role assignment has not propagated yet; wait a minute and run the script again.

## Things it does not do

- It leaves the storage account's public endpoint on (with keys off and Entra ID required). Locking it to a private endpoint means your CI runners need network line of sight, which is a hub/runner decision rather than a bootstrap one.
- It does not create the CI identities or their federated credentials. That is covered in [ci-cd.md](ci-cd.md).
