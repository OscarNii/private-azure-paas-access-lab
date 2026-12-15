# Troubleshooting — Private Azure PaaS Access Lab

Failure modes for private endpoints, in the order to check them: **DNS first**, then endpoint state, then firewall/public-access settings, then authorisation.

## 1. FQDN resolves to a public IP from inside the VNet

The most common private-endpoint failure. The client is not getting the Private DNS answer.

Check, in order:

- **Zone link**: is `privatelink.blob.core.windows.net` (or `privatelink.vaultcore.azure.net`) linked to the VNet the client actually sits in? A link to a different VNet does nothing for this client. `validate.ps1` lists links.
- **Zone name exactness**: the zone must be exactly `privatelink.blob.core.windows.net` / `privatelink.vaultcore.azure.net`. A typo'd or custom-named zone never matches the CNAME target.
- **A record exists**: the DNS zone group on the private endpoint creates it. If missing, check the endpoint's DNS configuration / zone group state; removing and re-adding the zone group forces record recreation.
- **Custom DNS servers on the VNet**: if the VNet points at custom DNS (e.g. a domain controller) instead of Azure-provided DNS, that server must forward privatelink zones to `168.63.129.16`, otherwise private answers never arrive. This lab uses Azure-provided DNS.
- **Client DNS cache / hosts file**: flush cache and check for stale hosts entries before deeper debugging.
- Remember the split: outside the VNet, public resolution is **correct behaviour**; only inside clients should get private answers.

## 2. Resolves privately but connection times out

- **NSG on the private-endpoint subnet**: inbound 443 must be allowed from the client subnet. Also confirm `privateEndpointNetworkPolicies` is `Enabled` — if disabled, NSG rules are not evaluated for endpoints at all (traffic flows regardless of rules, which masks design errors).
- **NSG on the client subnet**: outbound 443 to `10.30.2.0/24` allowed; check for higher-priority deny rules.
- **Route tables**: a UDR forcing traffic to a firewall/NVA that drops or asymmetric-routes it. This lab has no UDRs; if you add one, retest.
- Test with `Test-NetConnection <fqdn> -Port 443` (or `nc -vz`) from the client to separate network reachability from application/auth errors.

## 3. Private endpoint stuck in Pending / Rejected

- Endpoints created in the same subscription as the target resource are auto-approved (as in this lab). **Pending** usually means the endpoint targets a resource in another subscription/tenant, where the resource owner must approve the connection on the target resource's networking blade.
- **Rejected/Disconnected** after a redeploy often means the target resource was recreated; delete and recreate the endpoint so it binds to the current resource ID.
- Check state with `validate.ps1` (connection state) or `Get-AzPrivateEndpoint`.

## 4. "Public network access is disabled" — from inside the VNet

This error inside the VNet almost always means the request still went to the **public** endpoint: DNS returned the public IP (see §1), or the tool was configured with a connection string/endpoint that bypasses the FQDN. Fix resolution first; do not "fix" it by re-enabling public access.

Conversely, the same error from your workstation is the design working.

## 5. Firewall / network ACL confusion

- With `publicNetworkAccess: Disabled`, storage/Key Vault network ACLs and trusted-service bypass settings are irrelevant to the data plane — there is no public path. ACLs only matter if public access is re-enabled (`Enabled` with selected networks).
- If you re-enable public access for a test, remember ACL default action is `Deny` in this lab, so you must also add your client IP — and remove both changes afterwards.

## 6. Authorisation errors (403) over a working private connection

Network is fine; identity is not.

- **RBAC propagation**: new role assignments can take several minutes to take effect. Wait and retry before changing anything.
- **Wrong role/scope**: Key Vault data plane needs a Key Vault data role (e.g. Secrets User) — management-plane roles like Contributor do not grant secret access under RBAC authorisation. Storage blob reads need Storage Blob Data Reader, not Reader.
- **Shared-key attempts**: with `allowSharedKeyAccess=false`, account-key/SAS auth fails by design; use Entra ID (`--auth-mode login`).
- **Managed identity token audience**: request tokens for the right resource (`https://storage.azure.com`, `https://vault.azure.net`).
- **Key Vault soft-delete name conflict** on redeploy: purge protection keeps the name reserved during retention; use a different prefix or wait out the 7 days.

## 7. Bastion / VM access problems

- Bastion requires the subnet to be named exactly `AzureBastionSubnet` and at least /26 — both satisfied here.
- VM has no public IP by design; if Bastion was not deployed (`-DeployBastion`), there is no SSH path — that is expected, not a fault.
- SSH key mismatch: the deployed public key must match your private key; password auth is disabled.

## Quick triage table

| Symptom | Likely layer | First check |
|---|---|---|
| Public IP inside VNet | DNS | Zone link + zone name + A record |
| Private IP, timeout | Network | NSGs both subnets, UDRs |
| Endpoint Pending | Approval | Target resource connection approval |
| Public-access-disabled error inside | DNS | Resolution path (§1) |
| 403 over private connection | Identity | RBAC role, scope, propagation |
| Key/SAS auth fails | By design | Use Entra ID auth |
