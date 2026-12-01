# LiberoManifest

Lightweight, cross-platform (`Windows` & `Linux`) bootstrapper helper for **Microchip Libero SoC** projects. It creates a new Git repository for your FPGA design, pulls the [`LiberoScripts`](https://github.com/eppidei/LiberoScripts) automation engine as a Git subtree, and initializes your `BuildCfg.tcl` file from the template.

> **Full Build & Configuration Workflow:** All documentation regarding the Tcl build flow, directory structure, HDL/constraint linking, and putting a Libero project under Git configuration control lives in **[`LiberoScripts/README.md`](https://github.com/eppidei/LiberoScripts)** (also available locally inside `<PROJECT_NAME>/scripts/README.md` right after running this helper).

---

## Quick Start

1. **Configure `LiberoManifest.cfg`**  
   Open `LiberoManifest.cfg` and fill in all 6 mandatory fields (no hidden defaults are used):
   ```ini
   PROJECT_NAME     = my_fpga_project
   SCRIPTS_REPO_URL = https://github.com/<your-org>/LiberoScripts.git
   SCRIPTS_BRANCH   = main
   SCRIPTS_PREFIX   = scripts
   CFG_TEMPLATE_SRC = scripts/BuildCfgTemplate.tcl
   CFG_DEST         = src/BuildCfg.tcl
   ```

2. **Run the Bootstrapper**
   * **Windows:** `.\LiberoManifest.bat`
   * **Linux:** `./LiberoManifest.sh`

   This creates `<PROJECT_NAME>/`, runs `git init` with a Libero-ready `.gitignore`, pulls `LiberoScripts` into `scripts/` via `git subtree`, and copies `BuildCfgTemplate.tcl` to `src/BuildCfg.tcl`.

3. **Next Steps (Hand-off to `LiberoScripts`)**  
   Open **`<PROJECT_NAME>/scripts/README.md`** (or visit the `LiberoScripts` repository) and follow the onboarding instructions to:
   * Export your `*_recursive.tcl` hierarchy and copy HDL/constraints into `src/`
   * Fill out `src/BuildCfg.tcl`
   * Run `scripts/LiberoProject.tcl` in Libero SoC and commit your project baseline to Git

---

## Helper CLI Options

| Flag | Description |
| :--- | :--- |
| `--manifest <file>` / `-m <file>` | Use a custom configuration file path (default: `./LiberoManifest.cfg`). |
| `--update` | Pull the latest `LiberoScripts` subtree updates into an existing `<PROJECT_NAME>` repo. |
| `--force-cfg` | Overwrite `CFG_DEST` (`src/BuildCfg.tcl`) with a fresh template copy (creates a `.bak` backup). |
| `-h` / `--help` | Show command usage and exit. |