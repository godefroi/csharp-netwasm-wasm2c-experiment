#!/usr/bin/env bash
# Step 3: build a CoreModule (plain core Wasm, no WASI, no Component Model).
# This is the output kind a non-component host (WAMR, wasm2c) would consume.
# First try with no world at all to see what the SDK does, then with a minimal
# hand-written world: the host supplies "print", the module exports "run".
set -euo pipefail
WT=$(find /root/.nuget/packages -type f -name wasm-tools -perm -u+x | head -1)

summarize() {  # $1 = wasm file, $2 = tag
  "$WT" print "$1" > "/work/logs/03-$2.wat"
  echo "== $2: $(stat -c %s "$1") bytes"
  for op in try_table throw_ref v128 memory.grow; do
    printf '   %-12s %s\n' "$op" "$(grep -c -- "$op" "/work/logs/03-$2.wat" || true)"
  done
  echo "   imports:"; grep '(import' "/work/logs/03-$2.wat" | sed 's/^/     /'
  echo "   memory/exports:"; grep -E '^\s*\((memory|export)' "/work/logs/03-$2.wat" | sed 's/^/     /'
}

mkdir -p /work/src && cd /work/src

echo "########## A: CoreModule, no world"
rm -rf CoreNoWorld && mkdir CoreNoWorld && cd CoreNoWorld
cat > CoreNoWorld.csproj <<'EOF'
<Project Sdk="NetWasm.Sdk/0.16.1">
  <PropertyGroup>
    <OutputType>CoreModule</OutputType>
    <TargetFramework>net10.0-netwasm</TargetFramework>
    <ImplicitUsings>disable</ImplicitUsings>
    <Nullable>enable</Nullable>
  </PropertyGroup>
</Project>
EOF
cat > Program.cs <<'EOF'
public static class Program
{
    public static int Add(int a, int b) => a + b;
}
EOF
if dotnet publish -c Release -o publish 2>&1 | tail -25; then :; fi
ls -la publish 2>/dev/null || true
for f in publish/*.wasm; do [ -f "$f" ] && summarize "$f" "noworld-$(basename "$f" .wasm)"; done
cd ..

echo "########## B: CoreModule with a minimal world"
rm -rf CoreHello && mkdir -p CoreHello/wit && cd CoreHello
cat > wit/hello.wit <<'EOF'
package exp:hello@0.1.0;

interface host {
  print: func(message: string);
}

world hello {
  import host;
  export run: func() -> s32;
}
EOF
cat > CoreHello.csproj <<'EOF'
<Project Sdk="NetWasm.Sdk/0.16.1">
  <PropertyGroup>
    <OutputType>CoreModule</OutputType>
    <TargetFramework>net10.0-netwasm</TargetFramework>
    <ImplicitUsings>disable</ImplicitUsings>
    <Nullable>enable</Nullable>
    <NetWasmWitPath>$(MSBuildProjectDirectory)/wit</NetWasmWitPath>
    <NetWasmWorld>exp:hello@0.1.0/hello</NetWasmWorld>
  </PropertyGroup>
  <ItemGroup>
    <!-- NetWasmWitPath alone generates no C# bindings (first attempt failed with
         NW1009); the NetWasmWit item is what runs the binding generator. -->
    <NetWasmWit Include="wit/hello.wit" World="exp:hello@0.1.0/hello" Namespace="CoreHello.Wit" Accessibility="Internal" />
  </ItemGroup>
</Project>
EOF
# Exercises exceptions (try/catch/finally) and a tight integer loop, since those
# are the two things that matter for the native port: EH lowering and raw speed.
cat > Program.cs <<'EOF'
using System;

namespace CoreHello.Wit;

internal static partial class HelloExports
{
    public static partial int Run()
    {
        HostImports.Print("hello from C# via a plain core module");

        int caught = 0;
        try { Throw(3); }
        catch (InvalidOperationException e) { caught = e.Message.Length; }
        finally { HostImports.Print("finally ran"); }
        HostImports.Print("caught exception, message length " + caught);

        // Bit-flip loop: the kind of thing that was painfully slow on NETMF.
        uint x = 0;
        for (int i = 0; i < 10_000_000; i++) x ^= (uint)i << (i & 7);
        HostImports.Print("loop result " + x);
        return 42;
    }

    static void Throw(int n)
    {
        if (n > 0) Throw(n - 1);
        throw new InvalidOperationException("boom");
    }
}
EOF
dotnet publish -c Release -o publish 2>&1 | tail -20
ls -la publish
for f in publish/*.wasm; do summarize "$f" "corehello-$(basename "$f" .wasm)"; done
