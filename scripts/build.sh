#!/usr/bin/env bash
# Build the modpack release zip from upstream source plus this repo's patches.
# Needs: git, python3, clang, clang++, lld-link, llvm-dlltool, llvm-rc, zip, sha256sum.
# Output: dist/dirttown-modpack.zip and dist/SHA256SUMS
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
UPSTREAM_URL="https://github.com/RaresKeY/dirt-town-mods"
UPSTREAM_COMMIT="93d69ecfa3d70faf32d55fbda4f883e1e4c9e19d"
VERSION="${MODPACK_VERSION:-$(cat "$ROOT/VERSION")}"

WORK="$(mktemp -d)"
trap 'rm -rf -- "$WORK"' EXIT
SRC="$WORK/dirt-town-mods"
STAGE="$WORK/stage/dirttown-modpack"

echo ">> Fetching upstream $UPSTREAM_URL @ $UPSTREAM_COMMIT"
git init -q "$SRC"
git -C "$SRC" remote add origin "$UPSTREAM_URL"
git -C "$SRC" fetch -q --depth 1 origin "$UPSTREAM_COMMIT"
git -C "$SRC" checkout -q FETCH_HEAD

echo ">> Applying patches"
for p in "$ROOT"/patches/*.patch; do
    echo "   $(basename "$p")"
    git -C "$SRC" apply --whitespace=nowarn "$p"
done

echo ">> Building"
mkdir -p "$STAGE/game/dt_mods/core-optimizations" "$STAGE/game/dt_mods/asset-overlay" "$STAGE/game/dt_mods/rock-bearing" "$STAGE/game/overlay"
( cd "$SRC" && python3 host/build.py --out "$WORK/host/version.dll" )
( cd "$SRC" && python3 mods/core-optimizations/build.py )
( cd "$SRC" && python3 mods/asset-overlay/build.py --out "$WORK/ao/asset_overlay.dll" )

cp "$WORK/host/version.dll" "$STAGE/game/version.dll"
cp "$SRC/mods/core-optimizations/mod.json" \
   "$SRC/mods/core-optimizations/build/core_optimizations.dll" "$STAGE/game/dt_mods/core-optimizations/"
cp "$SRC/mods/asset-overlay/mod.json" "$WORK/ao/asset_overlay.dll" "$STAGE/game/dt_mods/asset-overlay/"
cp "$ROOT"/overlay/*.toml.patch "$STAGE/game/overlay/"
bash "$ROOT/plugins/rock-bearing/build.sh" "$SRC/sdk" "$STAGE/game/dt_mods/rock-bearing/rock_bearing.dll"
cp "$ROOT/plugins/rock-bearing/mod.json" "$STAGE/game/dt_mods/rock-bearing/"
mkdir -p "$STAGE/extras/mangohud"
cp "$ROOT/extras/mangohud/wine-dirttown.conf" "$STAGE/extras/mangohud/"
cp "$ROOT/README.md" "$ROOT/LICENSE" "$ROOT/THIRD_PARTY.md" "$STAGE/"
printf '%s\n' "$VERSION" > "$STAGE/VERSION"
printf 'upstream %s @ %s\n' "$UPSTREAM_URL" "$UPSTREAM_COMMIT" > "$STAGE/SOURCE"

( cd "$STAGE/game" && find . -type f -print0 | sort -z | xargs -0 sha256sum ) > "$STAGE/game.sha256"

mkdir -p "$ROOT/dist"
ZIP="$ROOT/dist/dirttown-modpack.zip"   # fixed name so releases/latest/download/ works
rm -f -- "$ZIP"
( cd "$WORK/stage" && zip -qr -X "$ZIP" dirttown-modpack )
( cd "$ROOT/dist" && sha256sum "$(basename "$ZIP")" > SHA256SUMS )
echo ">> Built $ZIP"
cat "$ROOT/dist/SHA256SUMS"
