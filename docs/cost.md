# Cost notes (estimates)

**These are estimates, not measurements.** I never applied this stack, so there is no bill behind any number here. They are rough ranges built from Azure pay-as-you-go list prices as I understood them in December 2026. Prices change, differ by region and currency, and your agreement may discount them. Run your own numbers in the [Azure pricing calculator](https://azure.microsoft.com/pricing/calculator/) before you budget anything.

## Assumptions

- USD, pay-as-you-go, Linux, West Europe or a similarly priced region. No reservations, savings plans or Azure Hybrid Benefit.
- 730 hours per month, with every pool sitting at its **minimum** node count. The autoscaler can raise this to the max counts in the table.
- Ephemeral OS disks, so there are no managed OS disks to pay for.
- Log volume depends almost entirely on what runs in the cluster. I give a wide range on purpose.
- The hub (firewall, VPN gateway, DNS resolver) is not included. In a real landing zone it is shared and often costs more than one spoke.

## dev (`envs/dev`)

| Item | Sizing | Rough monthly range |
|---|---|---|
| AKS control plane | Free tier | $0 |
| System pool | 1 x Standard_D2ds_v5 (max 3) | $80-100 per node |
| `apps` pool | 1 x Standard_D2ds_v5 (max 3) | $80-100 per node |
| `spot` pool | 0 nodes at rest (max 3 x D4ds_v5) | $0 at rest; spot price varies, often 60-90% below on-demand |
| Standard load balancer + 1 public IP | AKS managed | $20-30 |
| ACR | Standard | ~$20 |
| Log Analytics | capped at 2 GB/day | $20-180 (the cap is the ceiling) |
| Key Vault, private DNS, storage for state | light use | under $5 |
| **Total at minimum scale** | | **roughly $220-450** |

The biggest lever in dev is turning it off: `az aks stop` stops the node VMs and the control plane (you still pay for disks and IPs, which here are small).

## prod (`envs/prod`)

| Item | Sizing | Rough monthly range |
|---|---|---|
| AKS control plane | Standard tier (uptime SLA) | ~$73 |
| System pool | 3 x Standard_D4ds_v5 (max 5) | $165-200 per node, so $500-600 |
| `apps` pool | 3 x Standard_D4ds_v5 (max 12) | $500-600 at minimum, up to ~$2,400 at max |
| Defender for Containers | per vCore: 24 vCores at minimum scale | $150-200 |
| Standard load balancer + 1 public IP | AKS managed | $20-30 (more with data processed) |
| ACR | Premium, zone redundant | ~$50, plus ~$50 per geo-replica if you add one |
| Private endpoints | 2 (ACR, Key Vault) | ~$15 plus $0.01/GB processed |
| Log Analytics | 3-15 GB/day ingested, 90-day retention | $200-1,400 |
| Key Vault, private DNS zones, state storage | light use | under $10 |
| **Total at minimum scale** | | **roughly $1,500-3,200** |

## Where the money actually goes

1. **Nodes.** Six D4ds_v5 nodes at rest are about two thirds of the prod estimate. Right-sizing pools and letting the autoscaler scale `apps` down at night matters more than anything else on this page.
2. **Log ingestion.** `kube-audit-admin` on a busy cluster and verbose application logs can quietly become the second largest line. That is why dev has a daily cap and why control plane categories are a variable. Basic/auxiliary log tables and data collection rule transformations are the next step; this repo does not configure them.
3. **Defender.** It is billed per vCore, so it grows with the node count. It is off in dev for that reason.

## Cheaper options I chose not to use in prod

- Free tier control plane: saves ~$73/month but drops the financially backed SLA.
- Fewer system nodes: 2 instead of 3 saves one node, but a zone outage during an upgrade would leave one system node.
- Standard ACR: saves ~$30/month but loses private endpoints, so the registry would have to be public.
- Spot nodes for `apps`: big savings for interruptible work only. Dev shows the pattern with a tainted spot pool.
