#!/bin/sh
# Compiles the Windows app's C# on Linux or macOS (no packaging, no PRI):
# catches compile errors before a run on the Windows PC.
set -e
cd "$(dirname "$0")/LaserdotPlus"
dotnet msbuild -restore -t:"ResolveReferences;CoreCompile" -p:EnableWindowsTargeting=true -p:Platform=x64 \
  -p:WindowsAppSDKSelfContained=false -p:EnableMsixTooling=false -v:m -nologo | grep -E "error|warning CS" && exit 1
echo "the Windows app compiles"
