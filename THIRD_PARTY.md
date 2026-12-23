# Third-party components

## RaresKeY / dirt-town-mods

- Source: https://github.com/RaresKeY/dirt-town-mods, commit `93d69ecfa3d70faf32d55fbda4f883e1e4c9e19d`
- Used: the runtime host (`version.dll`), `core-optimizations` and `asset-overlay`, built from that source with `patches/*.patch` applied.
- License: the upstream repository does not state a license. All rights to that code remain with its author. The release zip contains binaries built from it so players can install the ports. **If the author objects, open an issue and the releases will be removed.** The patches here are offered upstream.
- Changes in `patches/`:
  - `0001`: Core Optimizations profiles for public 27535554 and staging4 27601761 (shader/PSO cache only; the other subsystems stay off on these builds). Every hook address was checked byte for byte against the real executables.
  - `0002`: Asset Overlay stock `.toml` dump, enabled only while `dt_overlays/_stock_dump/` exists.

## SRP1612 / dirttown-survey-design (S&D Complete 1.2.0.0)

- Source: https://github.com/SRP1612/dirttown-survey-design, MIT License.
- Not included in this repository or its releases. The installers download the official release zip and check `sha256 55614e1b…f0367` (zip) and `f1555d5d…cbc261` (version.dll).
- Bundles Dirt Town Mod Loader by veilednet (https://github.com/veilednet/DirtTownModLoader) and Dear ImGui; see the licenses inside the S&D zip.

## Dirt Town

Dirt Town is © Skyturns. No game files are included. The overlay patches contain only a few setting names and values.
