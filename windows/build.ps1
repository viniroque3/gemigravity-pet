$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
dotnet publish "$Root\GemiGravityPet.csproj" `
  -c Release `
  -r win-x64 `
  --self-contained false `
  -p:PublishSingleFile=true `
  -o "$Root\..\dist\windows"
Write-Host "Built Windows binary in dist\windows\GemiGravityPet.exe"
