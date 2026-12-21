# From pull request to a locked-down AKS platform, without a single stored secret

A Terraform landing zone for AKS where the secure setting is the default, the insecure combination fails at `terraform plan`, and nobody can apply a plan they did not review.

![How terraform-azure-aks-landing-zone works](img/how-it-works.svg)

*The diagram is animated: each numbered step sends a packet along its arrow on a 16-second loop. A GIF version for sharing is in [`img/how-it-works.gif`](img/how-it-works.gif).*

> **Before anything else:** I built this from scratch with sample values, and I have never run `terraform apply` against a real Azure subscription. Every test uses a mocked `azurerm` provider, every ID in the repo is a placeholder, and the plan and apply workflows skip themselves on this public repo because no Azure credentials are configured. Steps 3 to 10 below describe what the code is written to do, and what the mocked tests check. They have not run against Azure.

## In one minute

- Six Terraform modules (network, Log Analytics, container registry, Key Vault, identity, AKS) and two environment stacks (`envs/dev`, `envs/prod`) build a spoke VNet, a private AKS cluster with Entra ID only access, workload identity and CNI Overlay with Cilium, plus ACR, Key Vault and Log Analytics, all wired together by managed identities.
- What should never vary is hard-coded (local accounts off, Azure RBAC, no ACR admin user, RBAC-mode Key Vault). What can vary is validated, so bad combinations fail at plan time with a clear message.
- CI needs no cloud at all: `terraform fmt`, `validate`, tflint, checkov, a terraform-docs drift check, shellcheck, zizmor, and 65 `terraform test` runs against a mocked provider.
- Plan and apply log in to Azure with GitHub OIDC. There are no client secrets in the repo or in GitHub settings.
- Apply waits for a human on a GitHub environment, then re-plans and refuses to continue unless a SHA-256 digest of the resource changes matches the plan that was reviewed.

## The problem

Most AKS examples I come across produce a cluster that works on day one and needs a security review on day two. The usual findings are a local admin kubeconfig that never expires, a public API server open to the internet, a registry with the admin user switched on, secrets copied into Kubernetes, and node identities with Contributor on the whole resource group.

The delivery side has its own version of this. A common pattern is a service principal secret stored as a GitHub secret, and a pipeline that plans on Monday and applies on Thursday. If someone changed state in between, the apply does something nobody looked at.

Here is the scenario I had in mind. A platform team gets a request on Friday afternoon: "we need a dev cluster for the new team, can you just make the API server public for now?" With most modules that is one variable, and it goes through. In this repo, a public API server without `api_server_authorized_ip_ranges` fails at `terraform plan` with "A public API server must be restricted with api_server_authorized_ip_ranges." Then the change still has to pass review, and the apply job checks that what gets applied is exactly what was reviewed.

## How it works, step by step

The numbers match the diagram.

### 1. Open a pull request

A change to `modules/` or `envs/` opens a pull request. That triggers `ci.yml` on every PR, and `plan.yml` for PRs that touch `envs/**`, `modules/**`, `scripts/plan-*.sh` or the plan workflow itself. Pull requests from forks never reach the plan job. The preflight step checks `github.event.pull_request.head.repo.fork`, and GitHub would not issue a fork an OIDC token anyway.

### 2. CI, with no cloud

`ci.yml` is static checks and mocked tests, and it gets no credentials. Its jobs are:

- `terraform fmt -check -recursive`
- `terraform validate` and `terraform test` in a matrix over all six modules and both envs
- tflint with the azurerm ruleset
- checkov
- a terraform-docs drift check on the module READMEs
- shellcheck plus the script tests in `tests/scripts/run.sh`
- zizmor on the workflows themselves

The workflow starts with `permissions: {}` and gives each job only `contents: read`. In the latest green run, all 65 `run` blocks passed and so did the 21 script checks.

### 3. OIDC login, with no stored secret

When Azure is wired up, the plan job asks GitHub for an OIDC token (a signed JWT) and gives it to Microsoft Entra ID through `azure/login` and the azurerm provider (`ARM_USE_OIDC: "true"`). Entra ID checks the token's issuer and subject against a federated credential on a read-only identity. The subject is `repo:<owner>/<repo>:environment:<env>-plan`. If they match, Entra ID returns a short-lived access token.

Nothing long-lived is stored in GitHub. Only the jobs that log in get `id-token: write`.

### 4. Plan and digest

The plan job runs `terraform plan -detailed-exitcode -out=tfplan`, converts the plan to JSON, and runs two scripts on it:

- `scripts/plan-summary.sh` writes a summary to the job summary. It lists resource addresses and counts, but no attribute values.
- `scripts/plan-digest.sh` prints a SHA-256 digest of the resource changes.

The digest is published for the reviewer. The plan file itself is deleted in an `if: always()` step. It is never uploaded, because artifacts on a public repo can be downloaded by anyone, and plan files contain attribute values.

### 5. Approval gate

`apply.yml` runs only when started manually, and only from `main`. The preflight step fails the run for any other ref. After the plan job, the `apply` job declares `environment: ${{ inputs.environment }}`. The `dev` and `prod` GitHub environments are meant to have required reviewers, deployment restricted to `main`, and "prevent self-review" on prod. The job sits there until someone approves. This is the gate in the diagram that opens.

### 6. Re-plan and compare

After approval, the apply job logs in again, this time as the write identity for that environment, and plans again. It computes the digest of the new plan and compares it with the reviewed digest, which it gets from the plan job's outputs. If they differ, the job stops with exit 1 and says why. That is the orange failure path in the diagram.

### 7. Apply

If the digests match, the job applies the exact plan file it just made: `terraform apply ... tfplan`. For prod, that is three resource groups (network, platform, aks), a spoke VNet with a node subnet and a private endpoint subnet, Log Analytics, a Premium ACR and an RBAC-mode Key Vault (both with public access off and a private endpoint), the cluster identities, the AKS cluster, and the workload identities. An existing hub VNet can be peered in, and egress can be sent through its firewall. Both are inputs only: this repo does not build a hub.

### 8. Kubelet identity gets AcrPull

The kubelet identity gets `AcrPull` on the registry, so nodes pull images without an `imagePullSecret`. The control plane identity gets `Network Contributor` on the node subnet, and `Managed Identity Operator` on the kubelet identity so it can attach that identity to the node scale sets.

### 9. Workload identity gets Key Vault Secrets User

Each entry in `workload_identities` becomes a user-assigned identity with a federated credential. The credential trusts the cluster's OIDC issuer for one Kubernetes service account. If the entry asks for it, the identity also gets `Key Vault Secrets User` on the vault. A pod using that service account swaps its projected token for an Entra ID token and reads secrets. That is the same pattern as step 3, one layer down, and again there is no client secret anywhere.

### 10. Logs go to the workspace

Control plane logs, Container Insights (through a data collection rule) and the Defender sensor send data to Log Analytics. The ACR and Key Vault diagnostics also go to the same workspace. Prod keeps 90 days. Dev keeps 30 days with a 2 GB/day cap.

## Under the hood

### Hard-code the non-negotiables, validate the rest

The AKS module has no variable for local accounts, RBAC or workload identity. These lines are fixed (`modules/aks/main.tf`):

```hcl
  # Identity: Entra ID only. No static kubeconfig credentials exist for this cluster.
  local_account_disabled            = true
  role_based_access_control_enabled = true
  oidc_issuer_enabled               = true
  workload_identity_enabled         = true
...
  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    network_data_plane  = local.network_data_plane
```

For the things that can vary, the module checks combinations in the variable blocks, using cross-variable validation (Terraform 1.9+). A registry with public access off and no private endpoint is valid as far as Azure is concerned, but nothing can reach it. So `modules/container-registry/variables.tf` rejects it:

```hcl
variable "public_network_access_enabled" {
...
  validation {
    condition     = var.public_network_access_enabled || var.sku == "Premium"
    error_message = "Disabling public network access requires the Premium SKU."
  }

  validation {
    condition     = var.public_network_access_enabled || var.private_endpoint != null
    error_message = "With public network access disabled the registry is unreachable unless private_endpoint is set."
  }
}
```

The trade-off is flexibility. Someone who really needs kubenet, Key Vault access policies or a local admin account has to fork the module. I think that is the right default for a platform module: fewer knobs means fewer ways to end up with a weak cluster.

### The plan digest closes the gap between "approve" and "apply"

Required reviewers on an environment stop an apply from running without approval. They do not guarantee that what gets applied is what was reviewed. State can move, or a different commit can land, between the two. The apply job re-plans and compares a digest (`scripts/plan-digest.sh`):

```bash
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
```

Only the parts that describe what will change go into the hash. `-S` sorts keys, and `sort_by(.address)` sorts resources. Timestamps, the Terraform version and variable values are left out, so two plans of the same change hash the same. The comparison step in `.github/workflows/apply.yml`:

```bash
          digest="$(scripts/plan-digest.sh plan.json)"
          if [ "$digest" != "$REVIEWED_DIGEST" ]; then
            echo "::error::The plan changed after review (reviewed $REVIEWED_DIGEST, now $digest). Re-run the workflow and review again."
            exit 1
          fi
```

I chose this over passing the plan file between jobs as an artifact. The simpler design would be "plan, upload, approve, download, apply". But on a public repo, artifacts can be downloaded by anyone, and plan files contain attribute values. The cost is one extra plan per apply, plus a failed run whenever something drifts in the approval window. I think a failed run is the right outcome in that case.

### One identity module, called twice

Cluster identities have to exist before the cluster. Workload identities need the cluster's OIDC issuer URL, which only exists after the cluster. Instead of two special-purpose modules, the generic `modules/identity` module is called twice. This is the second call in `envs/prod/main.tf`:

```hcl
module "workload_identity" {
  source = "../../modules/identity"
...
  identities = {
    for name, w in var.workload_identities : "id-${local.name}-${name}" => {
      federated_credentials = {
        "aks-${w.namespace}-${w.service_account}" = {
          issuer  = module.aks.oidc_issuer_url
          subject = "system:serviceaccount:${w.namespace}:${w.service_account}"
        }
      }
    }
  }
```

One role assignment does not fit this pattern: Managed Identity Operator for the control plane on the kubelet identity. Its scope is an output of the same module call, so it lives in the env as a plain `azurerm_role_assignment`, which avoids a self-reference.

### CNI Overlay with Cilium

With CNI Overlay, pods take IPs from `pod_cidr` (192.168.0.0/16), not from the VNet. A /22 node subnet is then enough for about a thousand nodes, and network policy comes from the same Cilium data plane. The trade-off is that pod IPs are not routable from the VNet, so anything that needs to reach a pod goes through a Service or an ingress. Because pod and service ranges are reused across clusters, the env stacks reject a VNet range that starts with `192.168.` or `172.16.`. The prod tests check that rule (`vnet_overlapping_pod_cidr_is_rejected`).

## How I tested it

Everything here runs without an Azure account.

| What | Count | Where it runs |
|---|---|---|
| `terraform test` against `mock_provider "azurerm"` | 8 test files, 65 `run` blocks: aks 19, network 9, container-registry 7, key-vault 7, identity 6, log-analytics 6, envs/prod 7, envs/dev 4 | locally (`make test`) and in the `ci` matrix |
| `terraform validate` | all 6 modules and both envs, against the real azurerm 5.16 schema | locally and CI |
| Script tests (`tests/scripts/run.sh`) | 21 checks on `plan-digest.sh`, `plan-summary.sh` and a dry run of `bootstrap-state.sh` | locally (`make scripts`) and CI |
| tflint, checkov, terraform-docs drift, zizmor | recursive over modules, envs and workflows | locally (`make lint`) and CI |

I got the counts by counting `run "` blocks in the test files, and checked them against the `Success! N passed, 0 failed.` lines in the latest green `ci` run. The README records that all 65 runs passed on my machine (Windows 11, Terraform 1.17.3, azurerm 5.16.0) on 19 December 2026. In that same CI run, checkov reported 0 failed checks. Every skip is inline with a written reason.

The env tests load the real `terraform.tfvars`, so they test the actual dev and prod configuration, not a separate fixture. A trimmed example from `envs/prod/tests/prod.tftest.hcl`:

```hcl
mock_provider "azurerm" {
  source = "../../tests/mocks"
}
...
run "prod_is_private_and_locked_down" {
  command = plan

  assert {
    condition     = output.aks_security_posture.private_cluster_enabled == true
    error_message = "Prod API server must be private."
  }
```

The shared mock file, `tests/mocks/azurerm.tfmock.hcl`, gives computed attributes realistic shapes. The azurerm provider validates IDs and UUIDs even when it is mocked, so random strings would fail.

The script tests check that the digest stays the same when resources, keys and metadata are reordered, and changes when a planned value changes. They also check that the summary never prints attribute values (the fixture's `10.20.0.0` must not appear), and that the bootstrap script turns off shared keys and public blob access.

What this does **not** prove: that Azure accepts the requests. Mocked tests cannot catch quotas, a VM size that is not offered in a zone, preview features, or API-side defaults.

The plan and apply workflows do run on this repo, but only their preflight job. A manual `plan` run went green after writing "Terraform plan skipped" to the job summary.

## What broke along the way

These come from the git history and the CI runs on `main`.

- **The first CI run was red in two places.** checkov reported 8 failed checks across six check IDs in the modules scan. Two examples: CKV_AZURE_168 (fewer than 50 pods per node) and CKV_AZURE_227 (host encryption). Some were real. Commit `5198c6d` turned host encryption on by default and made `max_pods >= 50` a validation rule, with a new test, `low_max_pods_is_rejected`. Others got inline skips with reasons. One example: checkov cannot read attributes inside an object variable such as `var.system_node_pool`.
- **Assertions on values that are unknown at plan time.** `terraform test` failed with "Unknown condition value" on an assertion that `private_dns_zone_id == null` for a public cluster. That attribute is Optional and Computed, so it is unknown at plan, and I dropped the assertion. The firewall test indexed a route set with `route[0]`, and sets cannot be indexed. It now uses `one(...)`.
- **A precondition that never got the chance to fire.** I put the rule "a Log Analytics workspace is required when monitoring is on" in a resource `precondition`. The provider rejected the null workspace on the data collection rule first ("Missing required argument"), so the test expecting my error failed. Commit `e6ddfe5` moved the check into variable validation, where it fails first and with a clear message. The same commit fixed a network test that expected two validation failures when only one fires.
- **The README overstated the test count.** It said "70+ run blocks". I counted them, and commit `38b5bb5` corrected it to 65.

## Limitations and what I'd do next

- **Never applied.** This is the big one. The first real apply could need fixes. The next step is a throwaway subscription, a dev apply, and then a list of whatever the mocks hid.
- **No hub.** Firewall, VPN or ExpressRoute, DNS resolver and Bastion are inputs, not something this repo builds. With a private API server you need some network path, or `az aks command invoke`, to use the cluster.
- **No Managed Prometheus or Grafana.** Container Insights and control plane logs are configured. Azure Monitor workspace and its data collection rules are not.
- **No Azure Policy assignments.** The add-on is on. Which initiatives to assign is left to the platform team.
- **No VNet flow logs and no Azure Monitor Private Link Scope.** Log Analytics ingestion goes over public endpoints with Entra auth.
- **No in-cluster bootstrap.** Nothing installs ingress, cert-manager, GitOps, or the sample app's ServiceAccount. Terraform stops at the Azure resources.
- **Host encryption needs a one-time feature registration** per subscription, otherwise the first apply fails.
- **The two envs repeat their module wiring.** I kept the duplication on purpose so that dev and prod differences are visible side by side.
- **Cost figures in [`cost.md`](cost.md) are estimates** from list prices, not from a bill.

## Try it yourself

No Azure account is needed. Requirements: Terraform >= 1.11 (I used 1.17.3). tflint 0.66, checkov, terraform-docs and shellcheck are optional, for the full lint.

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

Pointing it at a real subscription is described in the [README](../README.md#pointing-it-at-a-real-subscription), [bootstrap-state.md](bootstrap-state.md) and [ci-cd.md](ci-cd.md). I have not done that myself, so treat it as the intended path, not a tested one.

## Glossary

- **OIDC (OpenID Connect) token:** a short-lived, signed JWT that GitHub issues to a workflow job. It says which repo, branch or environment the job runs for, and it contains no secret.
- **Federated credential:** a trust rule on an Entra ID identity: "accept tokens from this issuer with this subject". It lets GitHub jobs or Kubernetes pods act as an Azure identity without a password.
- **Workload identity:** the AKS feature where a pod's Kubernetes service account token is exchanged for an Entra ID token through a federated credential.
- **Managed identity (user-assigned):** an Azure identity that you create as a resource and give to services, such as the AKS control plane or the kubelet. Azure manages its credentials.
- **Kubelet identity:** the identity the node VMs use, for example to pull images from ACR with the `AcrPull` role.
- **CNI Overlay:** an AKS networking mode where pods get IPs from a private overlay range instead of the VNet, which saves VNet address space.
- **Private endpoint:** a network interface in your subnet that gives a PaaS service, such as ACR or Key Vault, a private IP, so its public endpoint can be switched off.
- **`mock_provider`:** a `terraform test` feature that replaces a real provider with fake responses, so tests can plan and "apply" without cloud credentials.
- **Plan digest:** here, a SHA-256 hash of the resource changes in a Terraform plan. It is used to prove that the applied plan is the one that was reviewed.
- **GitHub environment with required reviewers:** a deployment target in GitHub settings. Jobs that use it pause until an allowed reviewer approves.
