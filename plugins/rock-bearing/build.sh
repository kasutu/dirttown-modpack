#!/usr/bin/env bash
# Build rock_bearing.dll. Usage: build.sh <path-to-upstream-sdk-dir> <output.dll>
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SDK="$1"; OUT="$2"
W="$(mktemp -d)"; trap 'rm -rf -- "$W"' EXIT
llvm-dlltool -m i386:x86-64 -d "$HERE/src/kernel32.def" -l "$W/kernel32.lib"
clang++ --target=x86_64-pc-windows-msvc -std=c++20 -O2 -Wall -Wextra -Werror -Wframe-larger-than=3072 \
  -I"$SDK" -ffreestanding -fno-exceptions -fno-rtti -funwind-tables -fno-stack-protector \
  -mno-stack-arg-probe -fno-builtin -c "$HERE/src/plugin_main.cpp" -o "$W/plugin_main.obj"
mkdir -p "$(dirname "$OUT")"
lld-link /dll /noimplib /entry:DllMain /nodefaultlib /machine:x64 /timestamp:1797580800 \
  "/out:$OUT" "$W/plugin_main.obj" "$W/kernel32.lib"
echo "Built $OUT ($(stat -c %s "$OUT") bytes)"
