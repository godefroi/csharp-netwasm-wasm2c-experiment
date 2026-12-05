# Runs a command in the toolchain container with this folder mounted at /work.
# NuGet cache lives in a named volume so packages survive between runs without
# bloating this folder. Usage: ./run.ps1 bash steps/01-hello.sh
podman run --rm -v "${PSScriptRoot}:/work" -v csharp-wasm-c-nuget:/root/.nuget csharp-wasm-c @args
