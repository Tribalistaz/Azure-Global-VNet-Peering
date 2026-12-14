param(
    [Parameter(Mandatory = $true)]
    [string] $ResourceGroupName,
    [string] $DeploymentName = 'global-vnet-peering-lab'
)
$ErrorActionPreference = 'Stop'
$deploymentJson = az deployment group show --resource-group $ResourceGroupName --name $DeploymentName --query properties.outputs --output json
if ($LASTEXITCODE -ne 0) { throw 'Could not read deployment outputs. Confirm the deployment succeeded and the deployment name is correct.' }
$outputs = $deploymentJson | ConvertFrom-Json
$westVmId = $outputs.westVmId.value
$eastVmId = $outputs.eastVmId.value
$westFqdn = $outputs.westVmFqdn.value
$eastFqdn = $outputs.eastVmFqdn.value
if (-not $westVmId -or -not $eastVmId -or -not $westFqdn -or -not $eastFqdn) {
    throw 'Required VM or DNS outputs were missing from the deployment.'
}
function Invoke-ConnectivityCheck {
    param(
        [string] $SourceVmId,
        [string] $SourceLabel,
        [string] $TargetFqdn
    )
    $remoteScript = @"
set -eu
echo 'Resolving $TargetFqdn'
getent hosts $TargetFqdn
echo 'Pinging $TargetFqdn'
ping -c 4 $TargetFqdn
"@
    Write-Host ''
    Write-Host "$SourceLabel to $TargetFqdn"
    $message = az vm run-command invoke --ids $SourceVmId --command-id RunShellScript --scripts $remoteScript --query "value[0].message" --output tsv
    if ($LASTEXITCODE -ne 0) { throw "Run Command failed while testing $SourceLabel to $TargetFqdn." }
    Write-Host $message
}
Invoke-ConnectivityCheck -SourceVmId $westVmId -SourceLabel 'West VM' -TargetFqdn $eastFqdn
Invoke-ConnectivityCheck -SourceVmId $eastVmId -SourceLabel 'East VM' -TargetFqdn $westFqdn
Write-Host ''
Write-Host 'Both directional DNS and ICMP checks completed.'
