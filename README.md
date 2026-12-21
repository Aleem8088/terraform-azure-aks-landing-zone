# terraform-azure-aks-landing-zone

[![ci](https://github.com/Aleem8088/terraform-azure-aks-landing-zone/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/Aleem8088/terraform-azure-aks-landing-zone/actions/workflows/ci.yml)

Terraform modules and two environment stacks (dev, prod) for a locked-down AKS platform on Azure: spoke network, Log Analytics, a private container registry, an RBAC-mode Key Vault, managed identities, and an AKS cluster with Entra ID only access, workload identity and CNI Overlay.

![How terraform-azure-aks-landing-zone works: animated data flow](docs/img/how-it-works.svg)

Read the full write-up: [docs/blog.md](docs/blog.md). For sharing, there is a GIF version at [docs/img/how-it-works.gif](docs/img/how-it-works.gif).

> **Not applied to a real cloud.** I built this from scratch and have not run `terraform apply` against a subscription. All tests use a mocked provider, every ID in the repo is a placeholder, and the plan/apply workflows are skipped here because no Azure credentials are configured. What is verified, and how, is listed under [How it is tested](#how-it-is-tested).

## Why I built it

Most AKS examples I see create a cluster that works on day one and then needs a security review on day two: local admin kubeconfigs, a public API server, a registry with the admin user on, secrets in Kubernetes, and node identities with Contributor on the resource group. I wanted the opposite starting point, where the secure setting is the default and the insecure combination fails at `terraform plan` with a clear message instead of in a pen-test report.

So the modules hard-code what should never vary (local accounts off, Azure RBAC, workload identity, no admin user on ACR, RBAC-mode Key Vault) and validate what can vary (a public API server must have authorized IP ranges, a private registry must have a private endpoint, pod and service CIDRs must not overlap, NSGs cannot open SSH to the internet).

## Architecture

```mermaid
flowchart LR
  hub["Hub VNet (optional)<br/>firewall, DNS"]
  subgraph spoke["Spoke VNet"]
    nodes["snet-aks-nodes<br/>system pool (tainted) + user pools<br/>autoscaled, zonal"]
    pe["snet-private-endpoints"]
  end
  aks["AKS<br/>private API (prod)<br/>Entra ID + Azure RBAC<br/>local accounts off<br/>CNI Overlay + Cilium<br/>OIDC + workload identity"]
  acr["ACR Premium<br/>no public access"]
  kv["Key Vault<br/>RBAC mode"]
  law["Log Analytics"]
  wi["Workload identity<br/>(per service account)"]

  spoke <-. peering .-> hub
  nodes -. "0.0.0.0/0 via firewall (optional)" .-> hub
  aks --- nodes
  pe --- acr
  pe --- kv
  aks -- "kubelet identity: AcrPull" --> acr
  wi -- "Key Vault Secrets User" --> kv
  aks -- "logs, Container Insights, Defender" --> law
```

More detail, including the identity flow and the dev vs prod differences: [docs/architecture.md](docs/architecture.md).

## What is in here

| Path | What it does |
|---|---|
| [`modules/network`](modules/network) | VNet, subnets, one NSG per subnet, optional hub peering, optional firewall route table, optional private DNS zones |
| [`modules/log-analytics`](modules/log-analytics) | Log Analytics workspace with validated retention and daily cap |
| [`modules/container-registry`](modules/container-registry) | ACR, private endpoint ready, admin user and anonymous pull always off |
| [`modules/key-vault`](modules/key-vault) | Key Vault in RBAC mode, purge protection, deny-by-default firewall, optional private endpoint |
| [`modules/identity`](modules/identity) | User-assigned identities, federated credentials, scoped role assignments |
| [`modules/aks`](modules/aks) | The cluster, user/spot node pools, autoscaler, maintenance windows, add-ons, control plane logs, Container Insights DCR |
| [`envs/dev`](envs/dev), [`envs/prod`](envs/prod) | Compositions of the modules with an `azurerm` remote state backend (partial config) |
| [`scripts/bootstrap-state.sh`](scripts/bootstrap-state.sh) | Creates the state storage account (keys off, versioning, soft delete, lock) |
| [`.github/workflows`](.github/workflows) | CI (no cloud), OIDC plan, approval-gated apply |

Each module README has a usage example and a generated inputs/outputs table (terraform-docs). Every variable has a type, a description, and validation where a wrong value is possible.

## Quickstart

Everything below runs without an Azure account.

Requirements: Terraform >= 1.11 (I used 1.17.3), and optionally tflint 0.66, checkov, terraform-docs and shellcheck for the full lint.

```bash
git clone https://github.com/Aleem8088/terraform-azure-aks-landing-zone.git
cd terraform-azure-aks-landing-zone

make test        # init + terraform test in all 6 modules and both envs (mocked provider)
make validate    # terraform validate everywhere
make lint        # fmt check, validate, tflint, checkov, README drift, zizmor
make scripts     # shellcheck + tests for the helper scripts
```

Without `make` (for example on Windows), the same thing for one directory:

```bash
terraform -chdir=envs/prod init -backend=false
terraform -chdir=envs/prod test
```

### Pointing it at a real subscription

I have not done this, so treat it as the intended path rather than a tested one.

1. Create the state storage: [docs/bootstrap-state.md](docs/bootstrap-state.md).
2. Register the host encryption feature once per subscription: `az feature register --namespace Microsoft.Compute --name EncryptionAtHost`.
3. Replace the placeholders in `envs/<env>/terraform.tfvars` (the all-zero admin group GUID, and in dev the `203.0.113.0/24` documentation range).
4. `az login`, then:
   ```bash
   cd envs/dev
   cp backend.hcl.example backend.hcl   # fill in from the bootstrap output
   export ARM_SUBSCRIPTION_ID=<subscription-id>
   terraform init -backend-config=backend.hcl
   terraform plan
   ```
5. For CI, set up the OIDC identities and GitHub environments in [docs/ci-cd.md](docs/ci-cd.md).

## How it is tested

| Check | Where | What it proves | What it does not prove |
|---|---|---|---|
| `terraform test` with `mock_provider "azurerm"`: 8 test files, 65 `run` blocks | every module and both envs, locally and in CI | the module asks Azure for the right thing (for example `local_account_disabled = true`, prod `private_cluster_enabled = true`, CNI Overlay, spot taints, which role each identity gets on which scope) and that bad input fails with the intended validation error | that Azure accepts the request, quotas, API-side defaults, or anything at runtime |
| `terraform validate` | every directory | config is valid against the real azurerm 5.16 provider schema | semantics |
| tflint (terraform preset `all` + azurerm ruleset 0.33) | recursive | naming, documented variables/outputs, typed variables, invalid VM sizes and other azurerm-specific mistakes | |
| checkov | modules + envs | no failed checks; each suppression is inline with a reason | |
| terraform-docs drift check | module READMEs | the inputs/outputs tables match the code | |
| shellcheck + `tests/scripts/run.sh` | scripts | plan digest is stable under reordering and changes when values change; summary prints no values; bootstrap script flags and validation (dry run) | the bootstrap script against real Azure |
| zizmor | workflows | no template injection, pinned actions, minimal permissions | |

The env tests load `terraform.tfvars`, so they test the actual dev and prod configuration, not a separate fixture. For example, `envs/prod/tests/prod.tftest.hcl` asserts that prod is private, has no local accounts, runs Defender, keeps ACR and Key Vault off the public internet, and switches to `userDefinedRouting` when a hub firewall is configured.

All 65 runs passed on my machine (Windows 11, Terraform 1.17.3, azurerm 5.16.0, 19 December 2026) and pass in the `ci` workflow on ubuntu-24.04 on every push.

## Design decisions and trade-offs

- **Hard-coded vs variable.** Local accounts, Azure RBAC, OIDC/workload identity, CNI Overlay, autoscaling, the ACR admin user and Key Vault RBAC mode are not variables. Fewer knobs means fewer ways to end up with a weak cluster; the cost is that someone who really needs kubenet or access policies has to fork the module.
- **Validation in variables, not only in Azure.** Cross-variable validation (Terraform 1.9+) lets the modules reject combinations that Azure would only reject at apply time, or worse, accept: a registry with public access off and no private endpoint is valid in Azure but unreachable.
- **Optional inputs wrapped in objects.** `diagnostics = { log_analytics_workspace_id = ... }` instead of a bare string, so `count` stays known at plan time even when the workspace is created in the same apply.
- **CNI Overlay with Cilium.** Pods do not consume VNet IPs, so a /22 node subnet is enough for about a thousand nodes, and network policy comes from the same data plane. The trade-off is that pod IPs are not routable from the VNet; anything that needs to reach a pod directly goes through a Service or ingress.
- **Two calls to the identity module.** Cluster identities have to exist before the cluster; workload identities need the cluster's OIDC issuer. One generic module called twice is simpler than two special-purpose ones. The one role assignment whose scope is an output of the same module call (Managed Identity Operator on the kubelet identity) is a plain resource in the env to avoid a self-reference.
- **Private DNS zones in the spoke.** Prod creates `privatelink.azurecr.io` and `privatelink.vaultcore.azure.net` and links them to the spoke so the stack is self-contained. In an enterprise landing zone these zones usually live in the hub and are populated by Azure Policy; the modules accept a zone ID or none for that case.
- **Dev is cheaper, not weaker on identity.** Dev drops private endpoints and the private API server (public, but locked to authorized ranges) and runs Free tier. It keeps Entra ID only access, workload identity and RBAC-mode Key Vault.
- **Apply re-plans and compares.** The apply job does not ship a plan file between jobs (artifacts are public on a public repo). It re-plans after approval and refuses to apply if a digest of the resource changes differs from the reviewed one.
- **Duplication between envs.** `envs/dev/main.tf` and `envs/prod/main.tf` repeat the module wiring. A shared root module would remove that, but having the differences visible side by side was more useful to me than DRY here.

## Limitations and what is not done

- **Never applied.** Mocked tests cannot catch API-side problems such as a VM size not available in a zone, quota, preview features, or provider behaviour that differs from the docs. The first real apply could need fixes.
- **No hub.** The hub (firewall, VPN/ExpressRoute, DNS resolver, Bastion) is an input, not something this repo builds. Prod plans fine standalone, but with a private API server you need some network path (or `az aks command invoke`) to use the cluster.
- **Managed Prometheus / Grafana** (Azure Monitor workspace + DCRs) is not configured. Container Insights and control plane logs are.
- **No Azure Policy assignments.** The add-on is enabled, but which policies to assign (for example the AKS baseline initiatives) is left to the platform team.
- **No VNet flow logs, no Azure Monitor Private Link Scope.** Log Analytics ingestion is over public endpoints with Entra auth.
- **No in-cluster bootstrap.** Nothing installs ingress, cert-manager, GitOps (Flux/Argo CD) or the sample app's ServiceAccount. Terraform stops at the Azure resources.
- **Host encryption is on by default** and needs a one-time feature registration per subscription (`az feature register --namespace Microsoft.Compute --name EncryptionAtHost`). Without it the first apply fails; set `host_encryption_enabled = false` on the AKS module if you cannot register it.
- **Cost figures are estimates** from list prices, not from a bill: [docs/cost.md](docs/cost.md).

## Repo layout

```
.
├── modules/
│   ├── aks/                  # cluster, node pools, monitoring wiring  (+ tests/)
│   ├── container-registry/   # ACR + private endpoint                  (+ tests/)
│   ├── identity/             # managed identities, federation, RBAC    (+ tests/)
│   ├── key-vault/            # Key Vault (RBAC) + private endpoint     (+ tests/)
│   ├── log-analytics/        # workspace                               (+ tests/)
│   └── network/              # VNet, subnets, NSGs, peering, UDR, DNS  (+ tests/)
├── envs/
│   ├── dev/                  # public API (IP-restricted), Free tier, spot pool
│   └── prod/                 # private API, Standard tier, private endpoints, Defender
├── scripts/
│   ├── bootstrap-state.sh    # state storage account
│   ├── plan-digest.sh        # digest of a plan's resource changes
│   └── plan-summary.sh       # values-free plan summary for job summaries
├── tests/scripts/            # tests + fixtures for the scripts
├── docs/                     # architecture, cost estimates, state bootstrap, CI/CD wiring
├── .github/workflows/        # ci.yml, plan.yml, apply.yml
├── .tflint.hcl  .checkov.yaml  .terraform-docs.yml  .pre-commit-config.yaml
└── Makefile
```

## License

MIT. See [LICENSE](LICENSE).
