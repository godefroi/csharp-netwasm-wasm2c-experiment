#!/usr/bin/env bash
# Step 1: stock NetWasm hello world from the template, published as the default
# WASI 0.3 component. Establishes that the toolchain works at all.
set -euxo pipefail
dotnet --version
dotnet new install NetWasm.Templates@0.16.1
rm -rf /work/src/Hello
mkdir -p /work/src
cd /work/src
dotnet new netwasm-app -n Hello
cd Hello
cat *.csproj
cat *.cs
dotnet publish -c Release -o publish/local
ls -la publish/local
