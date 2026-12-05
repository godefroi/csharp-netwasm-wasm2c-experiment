# C# -> Wasm (NetWasm) -> C (wasm2c) toolchain.
# Debian-based .NET SDK image: NetWasm needs glibc >= 2.28 and SDK >= 10.0.303.
FROM mcr.microsoft.com/dotnet/sdk:10.0

RUN apt-get update && apt-get install -y --no-install-recommends \
        cmake ninja-build g++ git python3 ca-certificates \
    && rm -rf /var/lib/apt/lists/*

# wabt pinned to the commit inspected during research (2026-12-01); distro wabt
# predates try_table/exnref support in wasm2c.
ARG WABT_COMMIT=48c46a456d48105e726a45c496ce5c1734393cfb
RUN git clone https://github.com/WebAssembly/wabt /opt/wabt-src \
    && cd /opt/wabt-src && git checkout $WABT_COMMIT && git submodule update --init \
    && cmake -S . -B build -G Ninja -DBUILD_TESTS=OFF -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/opt/wabt \
    && cmake --build build && cmake --install build \
    && mkdir -p /opt/wabt/wasm2c && cp -r wasm2c/*.c wasm2c/*.h wasm2c/*.inc /opt/wabt/wasm2c/ \
    && cp -r third_party/simde /opt/wabt/simde \
    && rm -rf /opt/wabt-src

ENV PATH="/opt/wabt/bin:${PATH}" \
    DOTNET_CLI_TELEMETRY_OPTOUT=1 \
    DOTNET_NOLOGO=1

WORKDIR /work
