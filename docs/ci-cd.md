# CI/CD

Three workflows live in `.github/workflows`.

| Workflow | Trigger | Needs Azure? | What it does |
|---|---|---|---|
| `ci.yml` | push to main, every PR | no | `terraform fmt`, `validate` and `test` (mocked) for every module and env, tflint, checkov, terraform-docs drift check, shellcheck + script tests, zizmor on the workflows |
| `plan.yml` | PRs touching `envs/`, `modules/`; manual | yes, read-only | `terraform plan` for dev and prod with OIDC |
| `apply.yml` | manual only, from main | yes | plan, wait for a human, re-plan, compare, apply |

On this public repository no Azure variables are set, so `plan.yml` and `apply.yml` run only their `preflight` job, which writes "skipped: not configured" to the job summary and exits green. Nothing in CI ever talks to Azure here.

## Hardening choices

- `permissions: {}` at the top of every workflow, then the minimum per job. Only the jobs that log in to Azure get `id-token: write`.
- Every third-party action is pinned to a full commit SHA with the version in a comment. Dependabot updates them with a 7-day cooldown.
- `persist-credentials: false` on every checkout.
- No `${{ }}` expressions inside `run:` scripts. Values reach the shell through `env:`.
- PRs from forks never reach the plan job (and GitHub would not issue them an OIDC token anyway).
- No plan files are uploaded as artifacts, and the job summary only lists resource addresses and counts. On a public repo both artifacts and summaries are public, and plans contain attribute values.
- The apply job re-plans after approval and refuses to continue unless a digest of the resource changes matches the plan that was reviewed (`scripts/plan-digest.sh`). This closes the gap where state or config changes between "approve" and "apply".

## Wiring it up to a subscription

You need four Entra ID identities (user-assigned managed identities or app registrations), one per GitHub environment:

| GitHub environment | Federated credential subject | Azure roles (suggested) |
|---|---|---|
| `dev-plan` | `repo:<owner>/<repo>:environment:dev-plan` | Reader on the dev subscription; Storage Blob Data Contributor on the state container (plans take a lease) |
| `dev` | `repo:<owner>/<repo>:environment:dev` | Contributor + Role Based Access Control Administrator (conditioned to the roles this stack assigns) on the dev subscription; Storage Blob Data Contributor on the state container |
| `prod-plan` | `repo:<owner>/<repo>:environment:prod-plan` | as dev-plan, on prod |
| `prod` | `repo:<owner>/<repo>:environment:prod` | as dev, on prod |

The apply identities need to create role assignments (AcrPull, Network Contributor, Managed Identity Operator, Key Vault Secrets User), which is why they need more than Contributor. Constrain that with an ABAC condition on the RBAC Administrator assignment instead of granting User Access Administrator.

Example for one identity (repeat per row):

```bash
az identity create -g rg-cicd -n id-gh-akslz-prod-plan
az identity federated-credential create -g rg-cicd --identity-name id-gh-akslz-prod-plan \
  --name github-prod-plan \
  --issuer https://token.actions.githubusercontent.com \
  --subject "repo:<owner>/<repo>:environment:prod-plan" \
  --audiences api://AzureADTokenExchange
```

Then in the GitHub repository settings:

1. **Variables (repository):** `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`, `TFSTATE_RESOURCE_GROUP`, `TFSTATE_STORAGE_ACCOUNT`, `TFSTATE_CONTAINER`.
2. **Environments:** create `dev-plan`, `prod-plan`, `dev`, `prod`. Set `AZURE_CLIENT_ID` in each, and `AZURE_SUBSCRIPTION_ID` too if prod has its own subscription (environment variables override repository variables).
3. On `dev` and `prod`: add **required reviewers**, restrict **deployment branches** to `main`, and turn on "prevent self-review" for prod.
4. Branch protection on `main`: require the `ci` checks.

There are no secrets to add. Nothing long-lived is stored in GitHub.
