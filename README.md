# Private Azure PaaS Access Lab

A hands-on Azure private-access lab by **Emmanuel Oscar Sowah Jnr**, designed to practise AZ-700 private access to Azure PaaS: private endpoints, Private DNS, and locking down public network access.

![Private PaaS access architecture](assets/architecture.svg)

> **Status:** designed and documented learning lab. The Bicep template compiles cleanly, but this lab has **not been deployed to Azure** yet. Nothing here contains credentials, tenant IDs, or production data, and no production claims are made.

## Goals

- Make Azure Storage and Key Vault reachable **only** from inside a VNet, via private endpoints.
- Understand the full private-access chain: private endpoint → DNS zone group → Private DNS zone → VNet link → name resolution to a private IP.
- Prove the negative: public data-plane access fails while private access succeeds.
- Use Microsoft Entra ID authorisation end to end (managed identity + RBAC) instead of account keys and access policies.
- Apply least-privilege NSGs, including NSG enforcement on the private-endpoint subnet itself.

## What this lab builds

| Component | Detail |
|---|---|
| VNet `vnet-paaslab` | `10.30.0.0/16` |
| `snet-workload` | `10.30.1.0/24` — optional test VM, no public IP |
| `snet-private-endpoints` | `10.30.2.0/24` — both private endpoints; NSG policies enabled |
| `snet-management` | `10.30.3.0/24` — admin/jump tooling |
| `AzureBastionSubnet` | `10.30.4.0/26` — always created (free); Bastion optional |
| Storage account | Public network access **disabled**, blob public access off, HTTPS only, TLS 1.2+, shared-key access off by default, network ACLs deny, private container `lab-data` |
| Key Vault | Public network access **disabled**, RBAC authorisation, soft delete (7 days), purge protection, network ACLs deny |
| Private endpoints | `pe-paaslab-storage-blob` (group `blob`), `pe-paaslab-keyvault` (group `vault`) |
| Private DNS zones | `privatelink.blob.core.windows.net`, `privatelink.vaultcore.azure.net`, linked to the VNet with registration disabled; records created by DNS zone groups |
| Log Analytics | `log-paaslab`, PerGB2018, 30-day retention |
| Optional test VM | Ubuntu 22.04, `Standard_B1s`, system-assigned managed identity, SSH key only — **off by default** |
| Optional Azure Bastion | Basic SKU — **off by default** |

When the test VM is enabled, its managed identity gets exactly two data-plane roles: **Key Vault Secrets User** on the vault and **Storage Blob Data Reader** on the storage account. No account keys, no vault access policies, no secrets in code.

## Security decisions

- **Public network access disabled** on both services — stronger than firewall rules alone; there is no public data-plane path to misconfigure.
- **Network ACLs set to deny** anyway, as defence in depth if public access is ever re-enabled.
- **Shared-key access off by default** (`allowSharedKeyAccess=false`): storage authorisation is Entra ID only. Trade-off: some older tools and SDK patterns that rely on account keys or SAS will not work; flip the parameter only to test that difference deliberately.
- **Key Vault RBAC authorisation** instead of access policies, with soft delete and purge protection so secrets cannot be silently destroyed. Note: purge protection means the vault name stays reserved while soft-deleted (7 days), so redeploying with the same name can fail until retention passes.
- **NSGs**: workload/management may reach the private-endpoint subnet on TCP 443; SSH inbound only from the Bastion/management subnets; explicit deny of internet inbound. The private-endpoint subnet has `privateEndpointNetworkPolicies: Enabled` so its NSG genuinely applies to the endpoints — without that setting the NSG is silently ignored for private endpoints.
- **No public IP on the VM**; administration is via Bastion. Password authentication disabled; SSH public key is a parameter (a public key is not a secret).

## Repository layout

```text
infra/main.bicep          VNet, NSGs, storage, Key Vault, private endpoints, Private DNS, optional VM/Bastion
scripts/deploy.ps1        WhatIf preview + explicit confirmation before deployment
scripts/validate.ps1      Read-only checks: public-access state, endpoint state, DNS zones/records
scripts/cleanup.ps1       Guarded resource-group deletion
docs/architecture.md      Design decisions and traffic/DNS flows
docs/validation.md        Test checklist and evidence to capture
docs/troubleshooting.md   DNS, approval, firewall and RBAC failure modes
data/topology.json        Machine-readable topology model
assets/architecture.svg   Architecture diagram
```

## Deploy

Prerequisites: Azure subscription, Az PowerShell (`Install-Module Az -Scope CurrentUser`), and permission to create resources and role assignments in a new resource group.

```powershell
./scripts/deploy.ps1 -Location westeurope
```

With the optional test VM and Bastion (both cost money while running):

```powershell
./scripts/deploy.ps1 -Location westeurope -DeployTestVm -DeployBastion -SshPublicKey (Get-Content ~/.ssh/id_ed25519.pub)
```

The script shows the current subscription/account, always runs a WhatIf preview first, and requires typing `yes` before deployment.

## Validate

```powershell
./scripts/validate.ps1
```

Read-only. It reports public-access state for storage and Key Vault, private-endpoint provisioning/connection state, Private DNS zone links and A records, and the DNS behaviour you should expect inside vs outside the VNet. See [docs/validation.md](docs/validation.md) for the full evidence checklist (public blocked vs private resolves).

## Cleanup

```powershell
./scripts/cleanup.ps1
```

Requires typing the resource group name. Remember the Key Vault remains soft-deleted with its name reserved until the 7-day retention period passes.

## Cost notes

Default deployment is close to free: VNet, subnets, NSGs, Private DNS zones/links and private endpoints are low/no cost at lab scale (private endpoints and DNS zones carry small hourly/query charges); storage Standard_LRS and Key Vault standard are pay-per-use and negligible empty; Log Analytics PerGB2018 only charges for ingested data. The real costs are the **optional** test VM and Azure Bastion, which is why both are off by default. Set a budget alert and delete the resource group after validation.

## AZ-700 mapping

- **Private access to Azure PaaS** — private endpoints for storage (blob) and Key Vault, group IDs, DNS zone groups.
- **Private DNS** — privatelink zones, VNet links, registration disabled, CNAME chain to the private IP.
- **Network security** — NSGs, least-privilege rules, NSG enforcement on private-endpoint subnets, disabling public network access.
- **Core networking** — VNet/subnet design, Bastion subnet requirements.
- **Identity integration** — managed identity with least-privilege RBAC data-plane roles.

## Limitations

- Designed and compile-validated only; **not yet deployed**, so no live evidence exists yet — the validation checklist describes the evidence to capture on first deployment.
- Single VNet, single region; no hub-and-spoke, firewall, or DNS forwarding to on-premises (see the companion hub-and-spoke lab for that shape).
- No sample secret or blob is created, to avoid hardcoded values; add your own from inside the VNet when testing.
- Diagnostic settings to Log Analytics are not wired up; the workspace is provisioned ready for them.
