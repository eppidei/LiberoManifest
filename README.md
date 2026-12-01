# LiberoManifest

Lightweight, cross-platform workspace and multi-repository bootstrapper for Microchip Libero SoC FPGA/SoC projects on both **Windows** (`LiberoManifest.bat`) and **Linux** (`LiberoManifest.sh`), driven by a single declarative `LiberoManifest.cfg` file.

## Why `LiberoManifest`?
- **Clean project vs. tooling separation:** Keeps `LiberoManifest` and `LiberoScripts` in their own repositories while initializing a dedicated local Git repository for your FPGA design workspace.
- **No heavy multi-repo overhead on Windows:** Avoids symlink/privilege and path-depth issues on corporate Windows workstations while still supporting branches, tags, and multi-repo checkouts from one manifest.
- **Safe configuration bootstrapping:** Copies `BuildCfgTemplate.tcl` (maintained alongside `LiberoScripts`) to `src/BuildCfg.tcl` once without overwriting local customizations on subsequent syncs (use `--force-cfg` to back up and refresh).
- **Cross-platform consistency:** Shares `LiberoManifest.cfg` across Windows batch and Linux bash scripts, automatically managing `.gitignore` rules for generated build/MSS outputs and cloned sub-repositories.

## Quick Start
1. Clone or download `LiberoManifest` into your new project directory.
2. Run `LiberoManifest.bat init` (Windows) or `./LiberoManifest.sh init` (Linux) to initialize the workspace Git repo, pull `LiberoScripts`, and create `src/BuildCfg.tcl`.
3. Edit `src/BuildCfg.tcl`, export your `*_recursive.tcl` hierarchy into `src/`, and run `scripts/LiberoProject.tcl` in Libero SoC.