#!/usr/bin/env bash
# Dirt Town modpack installer for Linux (Steam / Proton).
#
#   curl -fsSL https://raw.githubusercontent.com/kasutu/dirttown-modpack/main/install.sh | bash
#   curl -fsSL https://raw.githubusercontent.com/kasutu/dirttown-modpack/main/install.sh | bash -s -- --uninstall
#
# Options:
#   --game-dir PATH   Dirt Town folder (default: found in your Steam libraries)
#   --no-std          Do not install Survey To Design (S&D) Complete
#   --mangohud        Also install the compact MangoHud strip config for Dirt Town
#   --zip PATH        Install from a local modpack zip instead of the latest release
#   --uninstall       Remove the modpack and restore the backed-up version.dll
set -euo pipefail

REPO="kasutu/dirttown-modpack"
STD_URL="https://github.com/SRP1612/dirttown-survey-design/releases/download/v1.2.0.0/survey_design-complete-1.2.0.0.zip"
STD_ZIP_SHA="55614e1be37d6028561a2e0922d93435932fd0262566cd8c36981848a14f0367"
STD_DLL_SHA="f1555d5d542c65418b88c2987bc75722bbe3a55e0286b3bfab4d53ef73cbc261"
EXE_PUBLIC="9f02cd8c62056b51927afb3ed1f094f2ffa8d0e5589c74083d604a2231cc906c"   # public 27535554
EXE_STAGING4="6161434fdf27273dc8df018da12a4fa0ee2c0e48658223e863aa693cc386d0c6" # staging4 27601761
MARKER=".dirttown-modpack.installed"

GAME_DIR="" ; WANT_STD=1 ; WANT_MANGOHUD=0 ; LOCAL_ZIP="" ; UNINSTALL=0
while [ $# -gt 0 ]; do
    case "$1" in
        --game-dir) GAME_DIR="$2"; shift 2 ;;
        --no-std) WANT_STD=0; shift ;;
        --mangohud) WANT_MANGOHUD=1; shift ;;
        --zip) LOCAL_ZIP="$2"; shift 2 ;;
        --uninstall) UNINSTALL=1; shift ;;
        -h|--help) sed -n '2,15p' "$0" 2>/dev/null || true; exit 0 ;;
        *) echo "Unknown option: $1" >&2; exit 2 ;;
    esac
done

say()  { printf '\033[1;32m>>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!!\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31mxx\033[0m %s\n' "$*" >&2; exit 1; }
sha()  { sha256sum "$1" | cut -d' ' -f1; }
for t in curl unzip sha256sum; do command -v "$t" >/dev/null || die "Missing required tool: $t"; done

find_game() {
    local roots=("$HOME/.local/share/Steam" "$HOME/.steam/steam" "$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam")
    local r vdf p
    for r in "${roots[@]}"; do
        vdf="$r/steamapps/libraryfolders.vdf"
        [ -f "$vdf" ] || continue
        while IFS= read -r p; do
            [ -f "$p/steamapps/common/Dirt Town/dirttown.exe" ] && { echo "$p/steamapps/common/Dirt Town"; return 0; }
        done < <(sed -n 's/^[[:space:]]*"path"[[:space:]]*"\(.*\)"/\1/p' "$vdf"; echo "$r")
    done
    return 1
}

[ -n "$GAME_DIR" ] || GAME_DIR="$(find_game)" || die "Dirt Town not found. Pass --game-dir \"/path/to/Dirt Town\"."
[ -f "$GAME_DIR/dirttown.exe" ] || die "No dirttown.exe in $GAME_DIR"
say "Game folder: $GAME_DIR"
if pgrep -f -- "$GAME_DIR/dirttown.exe" >/dev/null 2>&1; then die "Dirt Town is running. Close it first."; fi

# ---------------------------------------------------------------- uninstall
if [ "$UNINSTALL" = 1 ]; then
    [ -f "$GAME_DIR/$MARKER" ] || die "No modpack install record ($MARKER) in the game folder."
    BK="$(sed -n 's/^backup=//p' "$GAME_DIR/$MARKER")"
    while IFS= read -r f; do
        [ -n "$f" ] && rm -f -- "$GAME_DIR/$f"
    done < <(sed -n 's/^file=//p' "$GAME_DIR/$MARKER")
    rmdir "$GAME_DIR/dt_mods/core-optimizations" "$GAME_DIR/dt_mods/asset-overlay" "$GAME_DIR/dt_mods/rock-bearing" "$GAME_DIR/dt_mods" "$GAME_DIR/overlay" 2>/dev/null || true
    if [ -n "$BK" ] && [ -f "$BK/version.dll" ]; then
        cp -- "$BK/version.dll" "$GAME_DIR/version.dll"
        say "Restored your previous version.dll from $BK"
    fi
    rm -f -- "$GAME_DIR/$MARKER"
    say "Modpack removed. You can drop WINEDLLOVERRIDES from the Launch Options if nothing else needs it."
    exit 0
fi

# ---------------------------------------------------------------- build check
EXE_SHA="$(sha "$GAME_DIR/dirttown.exe")"
case "$EXE_SHA" in
    "$EXE_PUBLIC")   say "Game build: public 27535554" ;;
    "$EXE_STAGING4") say "Game build: staging4 27601761"
                     if [ "$WANT_STD" = 1 ]; then warn "S&D 1.2.0.0 does not support staging4 yet; skipping it."; WANT_STD=0; fi ;;
    *) die "Unsupported dirttown.exe build (sha256 $EXE_SHA). Supported: public 27535554, staging4 27601761." ;;
esac

TMP="$(mktemp -d)"
trap 'rm -rf -- "$TMP"' EXIT

# ---------------------------------------------------------------- modpack
if [ -n "$LOCAL_ZIP" ]; then
    cp -- "$LOCAL_ZIP" "$TMP/modpack.zip"
else
    say "Downloading the latest modpack release"
    curl -fsSL -o "$TMP/modpack.zip" "https://github.com/$REPO/releases/latest/download/dirttown-modpack.zip"
    curl -fsSL -o "$TMP/SHA256SUMS" "https://github.com/$REPO/releases/latest/download/SHA256SUMS"
    want="$(sed -n 's/^\([0-9a-f]\{64\}\)[[:space:]]\+\*\?dirttown-modpack.zip$/\1/p' "$TMP/SHA256SUMS")"
    [ -n "$want" ] && [ "$(sha "$TMP/modpack.zip")" = "$want" ] || die "Modpack zip checksum mismatch."
fi
unzip -q "$TMP/modpack.zip" -d "$TMP/x"
PACK="$TMP/x/dirttown-modpack"
( cd "$PACK/game" && sha256sum -c --quiet ../game.sha256 ) || die "Modpack contents failed their checksums."

# ---------------------------------------------------------------- S&D
if [ "$WANT_STD" = 1 ]; then
    say "Downloading Survey To Design 1.2.0.0 Complete from its official release"
    curl -fsSL -o "$TMP/std.zip" "$STD_URL"
    [ "$(sha "$TMP/std.zip")" = "$STD_ZIP_SHA" ] || die "S&D zip checksum mismatch."
    unzip -q -j "$TMP/std.zip" '*/version.dll' -d "$TMP/std"
    [ "$(sha "$TMP/std/version.dll")" = "$STD_DLL_SHA" ] || die "S&D version.dll checksum mismatch."
fi

# ---------------------------------------------------------------- backup
BK="$HOME/DirtTown-backups/modpack-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$BK"
OUR_HOST_SHA="$(sed -n 's/^\([0-9a-f]\{64\}\)  \.\/version\.dll$/\1/p' "$PACK/game.sha256")"
if [ -f "$GAME_DIR/version.dll" ] && [ "$(sha "$GAME_DIR/version.dll")" != "$OUR_HOST_SHA" ]; then
    cp -- "$GAME_DIR/version.dll" "$BK/version.dll"
    warn "Your existing version.dll (another loader or S&D edition) is backed up to $BK and replaced."
fi
for f in "$GAME_DIR"/dt_chainload_*.dll; do [ -f "$f" ] && cp -- "$f" "$BK/"; done
[ -d "$GAME_DIR/mod_configs" ] && cp -a -- "$GAME_DIR/mod_configs" "$BK/"
[ -d "$GAME_DIR/overlay" ] && cp -a -- "$GAME_DIR/overlay" "$BK/"
say "Backup: $BK"

# ---------------------------------------------------------------- install
cp -r -- "$PACK/game/." "$GAME_DIR/"
FILES="$(cd "$PACK/game" && find . -type f | sed 's|^\./||')"
if [ "$WANT_STD" = 1 ]; then
    cp -- "$TMP/std/version.dll" "$GAME_DIR/dt_chainload_survey_design.dll"
    FILES="$FILES"$'\n'"dt_chainload_survey_design.dll"
fi
{
    echo "version=$(cat "$PACK/VERSION")"
    echo "backup=$BK"
    printf '%s\n' "$FILES" | sed 's/^/file=/'
} > "$GAME_DIR/$MARKER"

if [ "$WANT_MANGOHUD" = 1 ]; then
    mkdir -p "$HOME/.config/MangoHud"
    if [ -f "$HOME/.config/MangoHud/wine-dirttown.conf" ]; then
        warn "Keeping your existing ~/.config/MangoHud/wine-dirttown.conf"
    else
        cp -- "$PACK/extras/mangohud/wine-dirttown.conf" "$HOME/.config/MangoHud/"
        say "Installed the MangoHud strip config (toggle with Right Shift + F12)"
    fi
fi

say "Installed modpack $(cat "$PACK/VERSION")."
cat <<EOF

  One more step in Steam: right-click Dirt Town > Properties > General > Launch Options:

      WINEDLLOVERRIDES="version=n,b" %command%
EOF
[ "$WANT_MANGOHUD" = 1 ] && echo '  (with the overlay:  WINEDLLOVERRIDES="version=n,b" mangohud %command%)'
cat <<EOF

  Check after launching: dt_mod_loader.log in the game folder lists core-optimizations
  and asset-overlay as active$( [ "$WANT_STD" = 1 ] && echo ", and dt_chainload_survey_design.dll as chainloaded" ).
  Uninstall: curl -fsSL https://raw.githubusercontent.com/$REPO/main/install.sh | bash -s -- --uninstall
EOF
