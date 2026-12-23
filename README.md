# Dirt Town modpack

A small, tested set of performance and quality-of-life mods for **Dirt Town**, installed with one command on Linux (Steam/Proton) or Windows.

| Part | What it does |
|---|---|
| **Native Mod Loader** (`version.dll`) | Runtime plugin host from [RaresKeY/dirt-town-mods](https://github.com/RaresKeY/dirt-town-mods). Chain-loads S&D Complete, so both run together. |
| **Core Optimizations**, ported | Shader/PSO cache and parallel pipeline compiler for public **27535554** and staging4 **27601761**. Grain GPU, terrain CPU-sim and tow-solver hooks stay off on these builds until they can be ported safely. |
| **Asset & TOML Overlay** | Applies `overlay/*.toml.patch` settings at load time, without modifying `data.pack`. |
| **Less tree & rock kickback** | Overlay patches: lighter trunks that tear out sooner, and loose rocks that slide off tracks and blades instead of catching. |
| **Rock Bearing** (experimental, public build only) | Parked rocks sink into soft soil when a heavy wheel presses them past the soil's bearing capacity, instead of tipping the machine. The rule is wheel load + rock weight over the rock's footprint, against the soil's `bearing` value from `materials.toml` (topsoil 250 kPa, sand 350, clay 400, dirt 410, gravel 600). Light machines stay under the limit and behave as stock. `DT_ROCK_BEARING=off` in the launch options turns it off; `DT_ROCK_BEARING_LOG=1` writes rate-limited per-rock decisions (soil, load, q vs bearing, sink step) to `dt_mod_loader.log`. Every player in a session needs it. |
| **Survey To Design (S&D) Complete 1.2.0.0** | Downloaded from [its official release](https://github.com/SRP1612/dirttown-survey-design/releases/tag/v1.2.0.0) and hash-checked. Public build only. |
| **MangoHud strip** (Linux, optional) | A compact one-line FPS / CPU / GPU / VRAM / RAM bar at the top centre. Right Shift + F12 toggles it. |

## Supported game builds

| Build | Core Optimizations | Overlay patches | S&D |
|---|---|---|---|
| public `27535554` | ✅ shader cache | ✅ | ✅ |
| staging4 `27601761` | ✅ shader cache | ✅ | ❌ (S&D does not support it yet) |

The installer checks the SHA-256 of `dirttown.exe` and refuses to install on any other build.

## Install

Close Dirt Town first.

**Linux (Steam / Proton)**

```bash
curl -fsSL https://raw.githubusercontent.com/kasutu/dirttown-modpack/main/install.sh | bash
```

With the MangoHud strip: `... | bash -s -- --mangohud`

Then set Steam → Dirt Town → Properties → General → **Launch Options**:

```
WINEDLLOVERRIDES="version=n,b" %command%
```

(with MangoHud: `WINEDLLOVERRIDES="version=n,b" mangohud %command%`)

**Windows (PowerShell)**

```powershell
irm https://raw.githubusercontent.com/kasutu/dirttown-modpack/main/install.ps1 | iex
```

### Installer options

| Linux | Windows | Meaning |
|---|---|---|
| `--game-dir PATH` | `-GameDir PATH` | Dirt Town folder, if it is not found automatically |
| `--no-std` | `-NoStd` | Skip S&D |
| `--zip PATH` | `-Zip PATH` | Install from a local modpack zip |
| `--mangohud` | – | Install the MangoHud strip config |
| `--uninstall` | `-Uninstall` | Remove the modpack and restore your previous `version.dll` |

To pass options on Windows: `& ([scriptblock]::Create((irm https://raw.githubusercontent.com/kasutu/dirttown-modpack/main/install.ps1))) -Uninstall`

### What the installer changes

- Backs up your existing `version.dll`, `dt_chainload_*.dll`, `mod_configs/` and `overlay/` to `~/DirtTown-backups/modpack-<time>/` (Windows: `%USERPROFILE%\DirtTown-backups\…`). **Saves are not backed up.** Copy them yourself before trying new mods.
- Installs `version.dll`, `dt_mods/core-optimizations/`, `dt_mods/asset-overlay/` and `overlay/*.toml.patch`, plus `dt_chainload_survey_design.dll` (S&D Complete).
- Writes `.dirttown-modpack.installed` in the game folder, which uninstall uses.
- Another loader or S&D edition in `version.dll` is replaced (it is in the backup). Use only one S&D edition.

### Check it works

After launching, `dt_mod_loader.log` in the game folder should contain:

```
[host] Pre-chainloaded sibling DLL: dt_chainload_survey_design.dll
[core-optimizations] active (shader PSO cache + parallel async gfx/cmp compiler only on this build).
[asset-overlay] Asset & TOML Overlay active (... patches=2 ...)
```

In game, **Ctrl+End** shows the S&D version.

## Tuning the tree & rock settings

Edit `Dirt Town/overlay/trees.toml.patch` and `overlay/rock.toml.patch`. Stock values are listed in each file's comments. Delete a file to return to stock.

To see every stock settings file: create the folder `Dirt Town/dt_overlays/_stock_dump/`, launch once, and the overlay copies every `.toml` the game reads into it. Overlay patches are skipped while that folder exists, so delete it afterwards.

These settings are global. In multiplayer, players without the same patches see different tree and rock physics.

## Build it yourself

Needs `git python3 clang clang++ lld-link llvm-dlltool llvm-rc zip`.

```bash
bash scripts/build.sh          # -> dist/dirttown-modpack.zip + dist/SHA256SUMS
bash install.sh --zip dist/dirttown-modpack.zip
```

`scripts/build.sh` fetches upstream at a pinned commit, applies `patches/*.patch` and builds the DLLs. GitHub Actions runs the same script, and pushing a `v*` tag publishes a release.

## Credits

- Native Mod Loader, Core Optimizations and Asset Overlay: **RaresKeY**, [dirt-town-mods](https://github.com/RaresKeY/dirt-town-mods). This repo carries only patches against commit `93d69ec`. See [THIRD_PARTY.md](THIRD_PARTY.md).
- Survey To Design: **SRP1612** (MIT), including Dirt Town Mod Loader by **veilednet**.
- Dirt Town by Skyturns. This is an unofficial fan modpack. No game files are included.
