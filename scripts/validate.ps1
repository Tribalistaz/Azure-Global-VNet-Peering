$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
Push-Location $projectRoot
try {
    New-Item -ItemType Directory -Path '.\build' -Force | Out-Null
    $bicepCommand = Get-Command bicep -ErrorAction SilentlyContinue
    $bicepPath = $null
    if ($bicepCommand) {
        $bicepPath = $bicepCommand.Source
    }
    else {
        $installedBicep = Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages\Microsoft.Bicep_Microsoft.Winget.Source_8wekyb3d8bbwe\bicep.exe'
        if (Test-Path -LiteralPath $installedBicep) {
            $bicepPath = $installedBicep
        }
    }
    $az = Get-Command az -ErrorAction SilentlyContinue

    if ($bicepPath) {
        & $bicepPath build '.\infra\main.bicep' --outfile '.\build\main.json'
        if ($LASTEXITCODE -ne 0) { throw 'Root Bicep build failed.' }
        & $bicepPath build '.\infra\modules\region.bicep' --outfile '.\build\region.json'
        if ($LASTEXITCODE -ne 0) { throw 'Regional module Bicep build failed.' }
        Copy-Item '.\parameters\dev.bicepparam.example' '.\build\dev.bicepparam' -Force
        & $bicepPath build-params '.\build\dev.bicepparam' --outfile '.\build\dev.parameters.json'
        if ($LASTEXITCODE -ne 0) { throw 'Bicep parameter file build failed.' }
        & $bicepPath lint '.\infra\main.bicep'
        if ($LASTEXITCODE -ne 0) { throw 'Root Bicep lint failed.' }
        & $bicepPath lint '.\infra\modules\region.bicep'
        if ($LASTEXITCODE -ne 0) { throw 'Regional module Bicep lint failed.' }
    }
    elseif ($az) {
        az bicep install
        if ($LASTEXITCODE -ne 0) { throw 'Bicep installation failed.' }
        az bicep build --file '.\infra\main.bicep' --outfile '.\build\main.json'
        if ($LASTEXITCODE -ne 0) { throw 'Root Bicep build failed.' }
        az bicep build --file '.\infra\modules\region.bicep' --outfile '.\build\region.json'
        if ($LASTEXITCODE -ne 0) { throw 'Regional module Bicep build failed.' }
        Copy-Item '.\parameters\dev.bicepparam.example' '.\build\dev.bicepparam' -Force
        az bicep build-params '.\build\dev.bicepparam' --outfile '.\build\dev.parameters.json'
        if ($LASTEXITCODE -ne 0) { throw 'Bicep parameter file build failed.' }
        az bicep lint --file '.\infra\main.bicep'
        if ($LASTEXITCODE -ne 0) { throw 'Root Bicep lint failed.' }
        az bicep lint --file '.\infra\modules\region.bicep'
        if ($LASTEXITCODE -ne 0) { throw 'Regional module Bicep lint failed.' }
    }
    else {
        throw 'Install the Bicep CLI or Azure CLI, then run this script again.'
    }

    Write-Host 'Bicep templates and example parameters compiled; templates linted successfully.'
}
finally {
    Pop-Location
}
