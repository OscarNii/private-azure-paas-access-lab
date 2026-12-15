[CmdletBinding()]
param(
    [string]$ResourceGroup = 'rg-paaslab',
    [string]$Location = 'westeurope',
    [string]$Prefix = 'paaslab',
    [switch]$DeployTestVm,
    [switch]$DeployBastion,
    [string]$SshPublicKey = '',
    [switch]$AllowSharedKeyAccess
)

$ErrorActionPreference = 'Stop'

if ($DeployTestVm -and [string]::IsNullOrWhiteSpace($SshPublicKey)) {
    throw 'Provide -SshPublicKey (a public key, e.g. the contents of ~/.ssh/id_ed25519.pub) when using -DeployTestVm.'
}

if (-not (Get-Module -ListAvailable -Name Az.Resources)) {
    throw 'Az PowerShell is required. Install it with: Install-Module Az -Scope CurrentUser'
}

$context = Get-AzContext
if (-not $context) {
    throw 'Sign in first with Connect-AzAccount and select the intended subscription.'
}

Write-Host "Subscription: $($context.Subscription.Name) ($($context.Subscription.Id))"
Write-Host "Account:      $($context.Account.Id)"
Write-Host "Resource group: $ResourceGroup"
Write-Host "Location: $Location"
Write-Host "Optional: TestVm=$DeployTestVm Bastion=$DeployBastion AllowSharedKeyAccess=$AllowSharedKeyAccess"
Write-Warning 'Confirm this is the subscription you intend to use before continuing.'

if (-not (Get-AzResourceGroup -Name $ResourceGroup -ErrorAction SilentlyContinue)) {
    New-AzResourceGroup -Name $ResourceGroup -Location $Location | Out-Null
}

$template = Join-Path $PSScriptRoot '../infra/main.bicep'
$parameters = @{
    location             = $Location
    prefix               = $Prefix
    deployTestVm         = [bool]$DeployTestVm
    deployBastion        = [bool]$DeployBastion
    sshPublicKey         = $SshPublicKey
    allowSharedKeyAccess = [bool]$AllowSharedKeyAccess
}

Write-Host 'Running WhatIf preview...'
Get-AzResourceGroupDeploymentWhatIfResult `
    -ResourceGroupName $ResourceGroup `
    -TemplateFile $template `
    -TemplateParameterObject $parameters

$confirmation = Read-Host 'Type yes to deploy exactly this lab'
if ($confirmation -ne 'yes') {
    Write-Host 'Deployment cancelled. Nothing was deployed.'
    return
}

$deployment = New-AzResourceGroupDeployment `
    -ResourceGroupName $ResourceGroup `
    -TemplateFile $template `
    -TemplateParameterObject $parameters `
    -Verbose

Write-Host "`nDeployment outputs:"
$deployment.Outputs.GetEnumerator() | ForEach-Object {
    Write-Host "  $($_.Key): $($_.Value.Value)"
}
Write-Host "`nNext: ./scripts/validate.ps1 -ResourceGroup $ResourceGroup"
