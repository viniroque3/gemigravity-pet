$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$Dist = Join-Path (Split-Path -Parent $Root) "dist"

Push-Location $Root
try {
    cargo build --release
    if (-not (Test-Path $Dist)) { New-Item -ItemType Directory -Path $Dist | Out-Null }
    Copy-Item "target\release\gemigravity-pet.exe" (Join-Path $Dist "GemiGravityPet-windows-x64.exe") -Force
    Write-Host "Built: $(Join-Path $Dist 'GemiGravityPet-windows-x64.exe')"
} finally {
    Pop-Location
}
