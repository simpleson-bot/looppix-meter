#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
meter_dotnet="${LOOPPIX_DOTNET:-$HOME/.local/share/looppix-build/dotnet/dotnet}"
export DOTNET_CLI_TELEMETRY_OPTOUT=1
export DOTNET_NOLOGO=1
for meter_arch in x64 arm64; do
  "$meter_dotnet" publish Windows/LooppixMeter.Desktop -c Release -r "win-$meter_arch" --self-contained true -p:DebugType=None -p:DebugSymbols=false -p:PublishTrimmed=false -o "$PWD/.build/windows-publish/win-$meter_arch"
done
python3 Windows/Scripts/package.py
