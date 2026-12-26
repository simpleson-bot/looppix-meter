$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '../..')
$env:DOTNET_CLI_TELEMETRY_OPTOUT = '1'
$env:DOTNET_NOLOGO = '1'
foreach ($meterArch in @('x64','arm64')) {
    dotnet publish Windows/LooppixMeter.Desktop -c Release -r "win-$meterArch" --self-contained true -p:DebugType=None -p:DebugSymbols=false -p:PublishTrimmed=false -o ".build/windows-publish/win-$meterArch"
    if ($LASTEXITCODE -ne 0) { throw "Publish failed: $meterArch" }
}
if (-not (Get-Command makensis -ErrorAction SilentlyContinue)) {
    $meterNsis = Join-Path ${env:ProgramFiles(x86)} 'NSIS'
    if (Test-Path (Join-Path $meterNsis 'makensis.exe')) { $env:PATH += ";$meterNsis" }
}
if (Get-Command py -ErrorAction SilentlyContinue) { py -3 Windows/Scripts/package.py }
else { python Windows/Scripts/package.py }
if ($LASTEXITCODE -ne 0) { throw 'Packaging failed' }
