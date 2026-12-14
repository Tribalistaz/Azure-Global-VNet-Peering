param(
    [Parameter(Mandatory = $true)]
    [string] $ResourceGroupName,
    [string] $SubscriptionId,
    [switch] $Apply
)
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
Push-Location $projectRoot
try {
    if (-not (Test-Path '.\parameters\dev.bicepparam')) {
        throw 'Copy parameters/dev.bicepparam.example to parameters/dev.bicepparam and edit the SSH public key and alert email first.'
    }
    $localParameters = Get-Content -Raw '.\parameters\dev.bicepparam'
    if ($localParameters -match 'REPLACE_WITH_YOUR_SSH_ED25519_PUBLIC_KEY') {
        throw 'Replace the example SSH public key in parameters/dev.bicepparam before preview or deployment.'
    }
    if ($localParameters -match 'replace-with-your-email@example.com') {
        throw 'Replace the example alert email in parameters/dev.bicepparam before preview or deployment.'
    }
    if ($SubscriptionId) {
        az account set --subscription $SubscriptionId
        if ($LASTEXITCODE -ne 0) { throw 'Could not select the requested Azure subscription.' }
    }
    & '.\scripts\validate.ps1'
    if ($LASTEXITCODE -ne 0) { throw 'Bicep validation failed.' }
    $groupExists = az group exists --name $ResourceGroupName
    if ($LASTEXITCODE -ne 0) { throw 'Could not check for the resource group.' }
    if ($groupExists -ne 'true') {
        throw 'Resource group not found. Create it first with az group create --name <name> --location eastus2.'
    }
    az deployment group what-if --resource-group $ResourceGroupName --template-file '.\infra\main.bicep' --parameters '.\parameters\dev.bicepparam'
    if ($LASTEXITCODE -ne 0) { throw 'Deployment preview failed.' }
    if ($Apply) {
        Write-Host 'Applying the Bicep deployment...'
        az deployment group create --name global-vnet-peering-lab --resource-group $ResourceGroupName --template-file '.\infra\main.bicep' --parameters '.\parameters\dev.bicepparam' --output table
        if ($LASTEXITCODE -ne 0) { throw 'Azure deployment failed.' }
    }
    else {
        Write-Host 'Preview only. Add -Apply to create the Azure resources.'
    }
}
finally {
    Pop-Location
}





