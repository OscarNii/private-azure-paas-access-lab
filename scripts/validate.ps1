[CmdletBinding()]
param(
    [string]$ResourceGroup = 'rg-paaslab',
    [string]$Prefix = 'paaslab',
    # Optional: FQDNs to TCP-test on port 443, e.g. the storage blob FQDN and
    # Key Vault FQDN from the deployment outputs. Meaningful results require
    # running this from inside the VNet (test VM / Bastion session).
    [string[]]$TestHostName = @()
)

# Read-only validation. This script changes nothing in Azure.
$ErrorActionPreference = 'Stop'

if (-not (Get-Module -ListAvailable -Name Az.Resources)) {
    throw 'Az PowerShell is required. Install it with: Install-Module Az -Scope CurrentUser'
}
if (-not (Get-AzContext)) {
    throw 'Sign in first with Connect-AzAccount and select the intended subscription.'
}

Write-Host '=== Storage account (expected: public access Disabled, shared key Disabled, TLS1_2) ==='
$storage = Get-AzStorageAccount -ResourceGroupName $ResourceGroup |
    Where-Object { $_.StorageAccountName -like "st$Prefix*" } |
    Select-Object -First 1
if (-not $storage) { throw "No storage account matching st$Prefix* in $ResourceGroup. Was the lab deployed?" }
$storage | Select-Object StorageAccountName, PublicNetworkAccess, AllowBlobPublicAccess,
    AllowSharedKeyAccess, MinimumTlsVersion, EnableHttpsTrafficOnly | Format-List

Write-Host '=== Key Vault (expected: public access Disabled, RBAC authorisation True, purge protection True) ==='
$vault = Get-AzKeyVault -ResourceGroupName $ResourceGroup |
    Where-Object { $_.VaultName -like "kv-$Prefix-*" } |
    Select-Object -First 1
if (-not $vault) { throw "No key vault matching kv-$Prefix-* in $ResourceGroup. Was the lab deployed?" }
$vault | Select-Object VaultName, PublicNetworkAccess, EnableRbacAuthorization,
    EnableSoftDelete, EnablePurgeProtection | Format-List

Write-Host '=== Private endpoints (expected: ProvisioningState Succeeded, connection Approved) ==='
foreach ($peName in @("pe-$Prefix-storage-blob", "pe-$Prefix-keyvault")) {
    $pe = Get-AzPrivateEndpoint -ResourceGroupName $ResourceGroup -Name $peName
    $conn = $pe.PrivateLinkServiceConnections[0]
    [pscustomobject]@{
        Name              = $pe.Name
        ProvisioningState = $pe.ProvisioningState
        ConnectionState   = $conn.PrivateLinkServiceConnectionState.Status
        PrivateIp         = ($pe.CustomDnsConfigs | ForEach-Object { $_.IpAddresses }) -join ', '
        Fqdn              = ($pe.CustomDnsConfigs | ForEach-Object { $_.Fqdn }) -join ', '
    } | Format-List
}

Write-Host '=== Private DNS zones, VNet links and records ==='
foreach ($zoneName in @('privatelink.blob.core.windows.net', 'privatelink.vaultcore.azure.net')) {
    $zone = Get-AzPrivateDnsZone -ResourceGroupName $ResourceGroup -Name $zoneName
    Write-Host "`n$zoneName (VNet links: $($zone.NumberOfVirtualNetworkLinks), record sets: $($zone.NumberOfRecordSets))"
    Get-AzPrivateDnsVirtualNetworkLink -ResourceGroupName $ResourceGroup -ZoneName $zoneName |
        Select-Object Name, RegistrationEnabled, VirtualNetworkLinkState | Format-Table -AutoSize
    Get-AzPrivateDnsRecordSet -ResourceGroupName $ResourceGroup -ZoneName $zoneName -RecordType A |
        Select-Object Name, @{n = 'Records'; e = { ($_.Records | ForEach-Object { $_.Ipv4Address }) -join ', ' } } |
        Format-Table -AutoSize
}

Write-Host '=== DNS resolution expectations ==='
Write-Host 'From INSIDE the VNet (test VM): the storage/Key Vault FQDNs must resolve via'
Write-Host '  <name>.privatelink.blob.core.windows.net / <name>.privatelink.vaultcore.azure.net'
Write-Host '  to the private endpoint IPs in 10.30.2.0/24.'
Write-Host 'From your workstation (outside the VNet): the FQDNs resolve to public IPs, but'
Write-Host '  data-plane requests must fail because public network access is disabled.'
Write-Host '  That failure is the expected evidence that the private-only design works.'

if ($TestHostName.Count -gt 0) {
    Write-Host "`n=== TCP 443 checks ==="
    foreach ($hostName in $TestHostName) {
        $result = Test-NetConnection -ComputerName $hostName -Port 443 -WarningAction SilentlyContinue
        [pscustomobject]@{
            HostName       = $hostName
            ResolvedIp     = ($result.ResolvedAddresses | ForEach-Object { $_.IPAddressToString }) -join ', '
            TcpTestSucceeded = $result.TcpTestSucceeded
        } | Format-List
    }
    Write-Host 'Inside the VNet: resolved IP in 10.30.2.0/24 and TcpTestSucceeded True.'
    Write-Host 'Outside the VNet: public IP; a successful TCP connect alone proves nothing -'
    Write-Host 'an actual data-plane request (e.g. listing blobs) must be rejected.'
}

Write-Host "`nValidation complete (read-only; nothing was changed)."
