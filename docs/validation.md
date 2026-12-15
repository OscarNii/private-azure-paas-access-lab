# Validation — Private Azure PaaS Access Lab

> The lab is designed and compile-validated but **not yet deployed**. This checklist is the evidence to capture on first deployment. The core proof is a pair: **public access blocked** from outside, **private access working** from inside.

## Automated read-only checks

```powershell
./scripts/validate.ps1
```

Expected results:

- [ ] Storage: `PublicNetworkAccess = Disabled`, `AllowBlobPublicAccess = False`, `AllowSharedKeyAccess = False`, `MinimumTlsVersion = TLS1_2`, HTTPS only.
- [ ] Key Vault: `PublicNetworkAccess = Disabled`, `EnableRbacAuthorization = True`, soft delete and purge protection enabled.
- [ ] Both private endpoints: `ProvisioningState = Succeeded`, connection state `Approved`, private IP inside `10.30.2.0/24`.
- [ ] Both Private DNS zones: one VNet link each, `RegistrationEnabled = False`, link state `Completed`.
- [ ] Each zone contains an A record for the service name pointing at the endpoint's private IP (created by the DNS zone group).

## Evidence 1 — public path is blocked (from your workstation)

Run from outside the VNet:

- [ ] `Resolve-DnsName <storage>.blob.core.windows.net` returns a **public** IP (no privatelink answer outside the VNet).
- [ ] A data-plane request fails, e.g. `az storage blob list --account-name <storage> --container-name lab-data --auth-mode login` returns a network/public-access error (HTTP 403).
- [ ] `az keyvault secret list --vault-name <vault>` similarly fails with a public-network-access error.
- [ ] Screenshot/save both error messages — this is the "public blocked" evidence.

Note: a successful TCP connect to port 443 from outside proves nothing on its own; the data-plane rejection is the evidence.

## Evidence 2 — private path resolves and works (from the test VM)

Deploy with `-DeployTestVm -DeployBastion`, connect via Bastion, then on the VM:

- [ ] `nslookup <storage>.blob.core.windows.net` shows the CNAME to `*.privatelink.blob.core.windows.net` and an A record in `10.30.2.0/24`.
- [ ] `nslookup <vault>.vault.azure.net` shows the CNAME to `*.privatelink.vaultcore.azure.net` and a private IP in `10.30.2.0/24`.
- [ ] `curl -I https://<storage>.blob.core.windows.net/lab-data` reaches the service (an auth-related response such as 403/409 from the service itself is fine — it proves network reachability; a timeout or connection reset would not).
- [ ] Managed-identity token works: `curl -H "Metadata:true" "http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=https://storage.azure.com"` returns a token (do not paste the token into notes/screenshots).
- [ ] With that identity, listing blobs in `lab-data` succeeds (Storage Blob Data Reader), and reading a test secret succeeds (Key Vault Secrets User). Create the test secret/blob first from inside the VNet — none is pre-created.
- [ ] Writing a blob or setting a secret with the VM identity **fails** (reader-only roles) — least privilege working as designed.

## Evidence 3 — NSG behaviour

- [ ] From the VM, TCP 443 to the private-endpoint IPs succeeds.
- [ ] SSH to the VM works via Bastion; the VM has no public IP to try directly.
- [ ] (Optional) Temporarily remove the workload→private-endpoints NSG allow rule and confirm 443 to the endpoint IP stops working, proving NSG enforcement on the private-endpoint subnet. Restore the rule afterwards.

## Evidence 4 — identity and authorisation

- [ ] Role assignments on the vault/storage show only the VM identity with the two reader roles (plus your own deployment rights).
- [ ] Account-key authentication to storage fails while `allowSharedKeyAccess=false`.
- [ ] Key Vault shows no access policies (RBAC authorisation mode).

## Capture for the portfolio

- Deployment outputs (names/endpoints), `validate.ps1` output, the two public-blocked errors, the two private `nslookup` results, and one successful private data-plane read. Redact tokens and subscription IDs before sharing.
