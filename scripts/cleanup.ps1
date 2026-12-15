[CmdletBinding()]
param(
    [string]$ResourceGroup = 'rg-paaslab'
)

$ErrorActionPreference = 'Stop'

if (-not (Get-AzContext)) {
    throw 'Sign in first with Connect-AzAccount and select the intended subscription.'
}

Write-Warning "This will permanently delete resource group '$ResourceGroup' and every resource inside it."
Write-Warning 'Note: the Key Vault has purge protection. After deletion it stays soft-deleted (name reserved) until the 7-day retention period passes.'
$confirmation = Read-Host 'Type the resource group name to continue'
if ($confirmation -ne $ResourceGroup) {
    Write-Host 'Cleanup cancelled.'
    return
}

Remove-AzResourceGroup -Name $ResourceGroup -Force -Verbose
Write-Host "Resource group '$ResourceGroup' deleted."
