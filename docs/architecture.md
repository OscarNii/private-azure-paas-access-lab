# Architecture — Private Azure PaaS Access Lab

> Designed/documented lab. The Bicep template compiles; the lab has not been deployed to Azure yet.

## Design intent

Azure PaaS services are reachable over public endpoints by default. This lab removes that path entirely for two representative services — **Azure Storage (blob)** and **Azure Key Vault** — and replaces it with private endpoints inside a VNet, so the only network route to the data plane is private, and the only authorisation route is Microsoft Entra ID.

## Components

| Layer | Resource | Key settings |
|---|---|---|
| Network | `vnet-paaslab` `10.30.0.0/16` | Four subnets (below) |
| Workload | `snet-workload` `10.30.1.0/24` | Optional test VM, managed identity, no public IP |
| Private endpoints | `snet-private-endpoints` `10.30.2.0/24` | `privateEndpointNetworkPolicies: Enabled` so the NSG applies |
| Management | `snet-management` `10.30.3.0/24` | Admin/jump tooling |
| Bastion | `AzureBastionSubnet` `10.30.4.0/26` | Subnet always present; Bastion host optional |
| Storage | `stpaaslab<unique>` | Public access disabled, blob public access off, HTTPS/TLS 1.2+, shared key off, ACL deny, container `lab-data` |
| Key Vault | `kv-paaslab-<unique>` | Public access disabled, RBAC auth, soft delete 7 d, purge protection, ACL deny |
| Private endpoints | `pe-paaslab-storage-blob`, `pe-paaslab-keyvault` | Group IDs `blob` / `vault`, each with a DNS zone group |
| Private DNS | `privatelink.blob.core.windows.net`, `privatelink.vaultcore.azure.net` | Linked to VNet, registration disabled |
| Monitoring | `log-paaslab` | PerGB2018, 30-day retention |

## How a private request flows

1. The test VM (or any VNet client) resolves `stpaaslab<unique>.blob.core.windows.net`.
2. Public DNS returns a CNAME to `stpaaslab<unique>.privatelink.blob.core.windows.net`.
3. Because the `privatelink.blob.core.windows.net` Private DNS zone is **linked to the VNet**, Azure DNS answers from that zone: the A record (created automatically by the private endpoint's **DNS zone group**) points to the endpoint's private IP in `10.30.2.0/24`.
4. The NSG on `snet-workload` allows outbound TCP 443 to the private-endpoint subnet; the NSG on `snet-private-endpoints` allows inbound 443 from workload/management and denies everything else.
5. Traffic reaches the storage data plane over Private Link. Authorisation is by Entra ID: the VM's managed identity holds **Storage Blob Data Reader**.
6. Key Vault follows the identical pattern via `privatelink.vaultcore.azure.net` and the **Key Vault Secrets User** role.

From outside the VNet, step 3 does not happen: the FQDN resolves to the public IP, but `publicNetworkAccess: Disabled` means the data plane rejects the request. Name resolution succeeding while access fails is expected — and is the evidence the design works.

## Key decisions

- **Disable public network access** rather than relying on firewall allow-lists: removes the public path instead of filtering it. Network ACLs are still set to deny as defence in depth.
- **Shared-key access off** (`allowSharedKeyAccess=false`): forces Entra ID authorisation and makes the managed-identity/RBAC story real. Consequence: account-key/SAS-based tooling breaks by design; the parameter exists to demonstrate that trade-off.
- **RBAC authorisation for Key Vault** instead of access policies: consistent with Azure RBAC elsewhere, supports Privileged Identity Management and conditional access on role activation.
- **Purge protection on**: protects against malicious/accidental permanent deletion; cost is that the vault name is reserved during soft-delete retention.
- **Registration disabled on DNS zone links**: records come from DNS zone groups, not VM auto-registration — auto-registration is for VM hostnames in a custom zone, and enabling it on privatelink zones is a common misconfiguration.
- **Dedicated private-endpoint subnet with NSG enforcement enabled**: centralises endpoint policy; without `privateEndpointNetworkPolicies: Enabled`, NSG rules are not evaluated for private-endpoint traffic.
- **VM and Bastion optional/off**: they are the only meaningful running costs; the private-access design can be reviewed and deployed without them, and enabled when hands-on validation is wanted.
- **No sample secret/blob**: avoids hardcoded values in source. Create test data from inside the VNet after deployment.

## What this lab deliberately does not do

- No hub-and-spoke, Azure Firewall, or forced tunnelling (covered by the companion hub-and-spoke lab).
- No on-premises DNS forwarding (conditional forwarders to `168.63.129.16` would be the next step for hybrid resolution).
- No diagnostic-settings wiring to Log Analytics yet.
- Single region; no private-endpoint failover or zone redundancy discussion.
