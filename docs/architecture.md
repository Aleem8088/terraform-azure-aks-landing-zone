# Architecture

This describes what `envs/prod` asks Azure to build. `envs/dev` is the same shape with the cost-heavy parts removed (see the table at the end). Nothing here has been applied to a real subscription; it is what the Terraform declares and what the mocked tests check.

## Prod network and platform

```mermaid
flowchart LR
  subgraph hub["Hub VNet (existing, optional)"]
    fw["Azure Firewall / NVA<br/>egress_firewall_private_ip"]
    dns["DNS resolver<br/>dns_servers"]
  end

  subgraph spoke["Spoke VNet 10.20.0.0/16 (rg-akslz-prod-network)"]
    subgraph nodes["snet-aks-nodes 10.20.0.0/22 + NSG"]
      sys["system pool<br/>3-5 x D4ds_v5, zones 1-3<br/>CriticalAddonsOnly taint"]
      apps["apps pool<br/>3-12 x D4ds_v5, zones 1-3"]
    end
    subgraph pe["snet-private-endpoints 10.20.4.0/24 + NSG (443 from VNet only)"]
      peacr["PE: registry"]
      pekv["PE: vault"]
    end
    rt["route table<br/>0.0.0.0/0 -> firewall<br/>(only when a firewall IP is set)"]
  end

  subgraph platform["rg-akslz-prod-platform"]
    acr["ACR Premium<br/>public access off, zone redundant"]
    kv["Key Vault<br/>RBAC mode, purge protection, public access off"]
    law["Log Analytics"]
  end

  subgraph aksrg["rg-akslz-prod-aks"]
    aks["AKS (private API)<br/>CNI Overlay + Cilium<br/>Entra ID + Azure RBAC, local accounts off<br/>OIDC issuer + workload identity"]
    idcp["id-...-control-plane"]
    idk["id-...-kubelet"]
    idw["id-...-sampleapp<br/>(federated to sample-app/sample-app)"]
  end

  spoke <-. "peering (optional)" .-> hub
  nodes -. "UDR (optional)" .-> rt -.-> fw
  aks --- nodes
  peacr --- acr
  pekv --- kv
  idk -- AcrPull --> acr
  idcp -- "Network Contributor" --> nodes
  idcp -- "Managed Identity Operator" --> idk
  idw -- "Key Vault Secrets User" --> kv
  aks -- "control plane logs, Container Insights (DCR), Defender" --> law
  acr -- diagnostics --> law
  kv -- "audit logs" --> law
```

## Identity flow for a workload

```mermaid
sequenceDiagram
  participant Pod as Pod (sa: sample-app)
  participant AKS as AKS OIDC issuer
  participant Entra as Microsoft Entra ID
  participant KV as Key Vault (RBAC)
  Pod->>AKS: projected service account token (aud api://AzureADTokenExchange)
  Pod->>Entra: exchange token for id-...-sampleapp
  Entra->>Entra: issuer + subject match the federated credential?
  Entra-->>Pod: access token for the managed identity
  Pod->>KV: GET secret (Key Vault Secrets User on this vault only)
```

No client secrets exist anywhere in this flow. The service account needs the annotation `azure.workload.identity/client-id: <client id>` (the env output `workload_identity_client_ids` prints it) and pods need the label `azure.workload.identity/use: "true"`.

## Why the identities are wired this way

| Identity | Role | Scope | Why |
|---|---|---|---|
| control plane | Network Contributor | node subnet | AKS joins NICs and internal load balancers to a subnet it does not own |
| control plane | Network Contributor | egress route table (only with a firewall) | AKS checks the route table when `outbound_type = userDefinedRouting` |
| control plane | Managed Identity Operator | kubelet identity | AKS assigns the kubelet identity to the node scale sets |
| kubelet | AcrPull | the registry | nodes pull images without an imagePullSecret |
| workload (per app) | Key Vault Secrets User | the vault | the app reads secrets, nothing else |

Cluster access for people is Azure RBAC on the cluster, granted to the Entra groups in `admin_group_object_ids`. There is no static kubeconfig because local accounts are disabled.

## dev vs prod

| | dev | prod |
|---|---|---|
| API server | public, `api_server_authorized_ip_ranges` required | private (`System` private DNS zone) |
| Control plane tier | Free | Standard (uptime SLA) |
| System pool | 1-3 x D2ds_v5 | 3-5 x D4ds_v5 |
| User pools | apps 1-3 x D2ds_v5, spot 0-3 x D4ds_v5 | apps 3-12 x D4ds_v5 |
| ACR | Standard, public endpoint, Entra auth only | Premium, private endpoint, zone redundant, export blocked |
| Key Vault | public endpoint, firewall allows the authorized ranges only | private endpoint, public access off |
| Defender sensor | off | on |
| Log Analytics | 30 days, 2 GB/day cap | 90 days, no cap |
| Hub peering / firewall egress | no | optional (`hub_peering`, `egress_firewall_private_ip`) |

Both: CNI Overlay with Cilium, host encryption, ephemeral OS disks, workload identity, Azure RBAC, local accounts off, Azure Policy add-on, Key Vault CSI driver, Image Cleaner, autoscaling on every pool, weekend/early-morning maintenance windows, control plane logs to Log Analytics.

## Address plan

| Range | Used for |
|---|---|
| 10.10.0.0/16 | dev VNet |
| 10.20.0.0/16 | prod VNet |
| 192.168.0.0/16 | pod CIDR (overlay, never routed outside the cluster) |
| 172.16.0.0/16 | service CIDR, CoreDNS at 172.16.0.10 |

The pod and service ranges are reused in both clusters because overlay traffic is SNATed to the node IP when it leaves the cluster. They must still not overlap anything a pod needs to reach, which is why the env stacks reject a VNet range starting with `192.168.` or `172.16.`.
