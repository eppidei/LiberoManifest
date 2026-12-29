#!/usr/bin/env bash
# ==============================================================================
# LiberoManifest.sh — Create a Libero Project Git Repo + Folder Tree + Subtree
# ==============================================================================
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

MANIFEST_FILE="$(pwd)/LiberoManifest.cfg"
if [[ ! -f "$MANIFEST_FILE" && -f "$SCRIPT_DIR/LiberoManifest.cfg" ]]; then
    MANIFEST_FILE="$SCRIPT_DIR/LiberoManifest.cfg"
fi

# Fixed internal layout (tightly coupled with LiberoScripts; not user-configurable)
SCRIPTS_PREFIX="scripts"
CFG_TEMPLATE_SRC="scripts/BuildCfgTemplate.tcl"
CFG_DEST="src/BuildCfg.tcl"

# Built-in defaults for optional manifest fields
DEFAULT_SCRIPTS_REPO_URL="https://github.com/eppidei/LiberoScripts.git"
DEFAULT_SCRIPTS_BRANCH="main"

# Values loaded from LiberoManifest.cfg
PROJECT_NAME=""
SCRIPTS_REPO_URL=""
SCRIPTS_BRANCH=""

FORCE_CFG=0
UPDATE_MODE=0
TREE_ONLY=0
SHOW_HELP=0

# ------------------------------------------------------------------------------
# Helper Functions
# ------------------------------------------------------------------------------
trim() {
    local s="$*"
    s="${s#"${s%%[![:space:]]*}"}"
    s="${s%"${s##*[![:space:]]}"}"
    if [[ ${#s} -ge 2 ]]; then
        if [[ "${s:0:1}" == '"' && "${s: -1}" == '"' ]]; then
            s="${s:1:${#s}-2}"
        elif [[ "${s:0:1}" == "'" && "${s: -1}" == "'" ]]; then
            s="${s:1:${#s}-2}"
        fi
    fi
    printf '%s' "$s"
}

show_help() {
    cat <<EOF

Usage:
  $(basename "$0") [--manifest <File>] [--tree] [--update] [--force-cfg]

Options:
  -m, --manifest <File>  Path to configuration file (default: ./LiberoManifest.cfg)
  --tree                 Recreate any missing src/ workspace folders in an existing repo
  --update               Pull latest LiberoScripts subtree (and verify src/ folders)
  --force-cfg            Overwrite $CFG_DEST from $CFG_TEMPLATE_SRC (creates .bak backup)
  -h, --help             Show this help message and exit

Configuration keys in LiberoManifest.cfg:
  PROJECT_NAME      [MANDATORY] Target project folder / Git repository name
  SCRIPTS_REPO_URL  [OPTIONAL ] Default: $DEFAULT_SCRIPTS_REPO_URL
  SCRIPTS_BRANCH    [OPTIONAL ] Default: $DEFAULT_SCRIPTS_BRANCH

EOF
}

load_manifest() {
    local cfg_file="$1"
    local raw_line clean_line k v

    while IFS= read -r raw_line || [[ -n "$raw_line" ]]; do
        raw_line="${raw_line%$'\r'}"
        raw_line="$(trim "$raw_line")"
        [[ -z "$raw_line" || "${raw_line:0:1}" == "#" ]] && continue

        # Strip inline '#' comments
        clean_line="$(trim "${raw_line%%#*}")"
        [[ -z "$clean_line" ]] && continue

        if [[ "${clean_line:0:1}" == "=" ]]; then
            echo "[ERROR] Missing key name before \"=\" in \"$cfg_file\": \"$clean_line\"" >&2
            echo "[TIP  ] Every setting must use \"KEY = VALUE\" format (e.g., PROJECT_NAME = my_libero_reference_design)." >&2
            return 1
        fi

        if [[ "$clean_line" != *"="* ]]; then
            echo "[ERROR] Invalid syntax (missing \"=\") in \"$cfg_file\": \"$clean_line\"" >&2
            echo "[TIP  ] Every setting must use \"KEY = VALUE\" format (e.g., PROJECT_NAME = my_libero_reference_design)." >&2
            return 1
        fi

        k="$(trim "${clean_line%%=*}")"
        v="$(trim "${clean_line#*=}")"

        case "${k^^}" in
            PROJECT_NAME)     PROJECT_NAME="$v" ;;
            SCRIPTS_REPO_URL) SCRIPTS_REPO_URL="$v" ;;
            SCRIPTS_BRANCH)   SCRIPTS_BRANCH="$v" ;;
            *)
                echo "[WARN ] Unknown key \"$k\" in \"$cfg_file\" (ignored)."
                echo "[TIP  ] Valid keys: PROJECT_NAME, SCRIPTS_REPO_URL, SCRIPTS_BRANCH"
                ;;
        esac
    done < "$cfg_file"
    return 0
}

require_field() {
    local fname="$1"
    local ftip="$2"
    local fval="${!fname:-}"

    if [[ -z "$fval" ]]; then
        echo "[ERROR] Missing mandatory field \"$fname\" in \"$MANIFEST_FILE\"." >&2
        echo "[TIP  ] $ftip" >&2
        MISSING=$((MISSING + 1))
        return 0
    fi
    if [[ "$fval" == *"<"* || "$fval" == *">"* ]]; then
        echo "[ERROR] Field \"$fname\" in \"$MANIFEST_FILE\" still contains a template placeholder (\"$fval\")." >&2
        echo "[TIP  ] Replace the placeholder value. $ftip" >&2
        MISSING=$((MISSING + 1))
        return 0
    fi
    return 0
}

resolve_target_path() {
    local p="${1%/}"
    if command -v realpath >/dev/null 2>&1 && realpath -m / >/dev/null 2>&1; then
        realpath -m "$p"
    elif [[ "$p" == /* ]]; then
        printf '%s\n' "$p"
    else
        printf '%s/%s\n' "$(pwd)" "${p#./}"
    fi
}

create_project_dirs() {
    # Fixed workspace directory layout required by LiberoScripts (not user-configurable).
    # Note: src/softconsole/hss is intentionally omitted so PullHssSubtree can add it via git subtree.
    local created_dirs=0
    local existing_dirs=0
    local d

    local project_dirs=(
        "ext_repos"
        "src"
        "src/hdl"
        "src/components"
        "src/constraints"
        "src/clients"
        "src/clients/ram"
        "src/clients/snvm"
        "src/clients/spi"
        "src/clients/uprom"
        "src/clients/envm"
        "src/softconsole"
        "src/userscripts"
        "src/MSS"
    )

    for d in "${project_dirs[@]}"; do
        if [[ ! -d "$d" ]]; then
            if [[ -e "$d" ]]; then
                echo "[ERROR] Cannot create folder \"$d\": a file with that name already exists." >&2
                return 1
            fi
            mkdir -p "$d" || return 1
            echo "[TREE] Created \"$d/\""
            created_dirs=$((created_dirs + 1))
        else
            existing_dirs=$((existing_dirs + 1))
        fi
    done

    if [[ "$created_dirs" -eq 0 ]]; then
        echo "[TREE] Verified project folder tree ($existing_dirs folder(s) already present)."
    else
        echo "[TREE] Created $created_dirs folder(s) ($existing_dirs already present)."
    fi
    return 0
}

fail_in_repo() {
    local err_code="${1:-1}"
    [[ "$err_code" -eq 0 ]] && err_code=1
    popd >/dev/null 2>&1 || true
    echo "[ERROR] Setup failed (exit code $err_code)." >&2
    exit "$err_code"
}

# ------------------------------------------------------------------------------
# 1. Parse operational CLI flags only
# ------------------------------------------------------------------------------
while [[ $# -gt 0 ]]; do
    case "$1" in
        -h|--help|help)
            SHOW_HELP=1
            shift
            ;;
        --force-cfg)
            FORCE_CFG=1
            shift
            ;;
        --update)
            UPDATE_MODE=1
            shift
            ;;
        --tree)
            TREE_ONLY=1
            shift
            ;;
        -m|-manifest|--manifest)
            if [[ $# -lt 2 || -z "${2:-}" ]]; then
                echo "[ERROR] Missing file path after \"$1\"." >&2
                echo "[TIP  ] Pass a valid config file, e.g.: $(basename "$0") --manifest ./LiberoManifest.cfg" >&2
                exit 1
            fi
            MANIFEST_FILE="$2"
            shift 2
            ;;
        *)
            echo "[ERROR] Unsupported command-line argument \"$1\"." >&2
            echo "[TIP  ] Project settings must be configured inside \"LiberoManifest.cfg\" (run $(basename "$0") --help for options)." >&2
            exit 1
            ;;
    esac
done

if [[ "$SHOW_HELP" -eq 1 ]]; then
    show_help
    exit 0
fi

# ------------------------------------------------------------------------------
# 2. Enforce presence of LiberoManifest.cfg
# ------------------------------------------------------------------------------
if [[ ! -f "$MANIFEST_FILE" ]]; then
    echo "[ERROR] Configuration file not found: \"$MANIFEST_FILE\"" >&2
    echo "[TIP  ] Copy \"LiberoManifest.cfg\" into \"$(pwd)\" (or pass --manifest <path>) and set PROJECT_NAME." >&2
    exit 1
fi

# ------------------------------------------------------------------------------
# 3. Parse LiberoManifest.cfg and apply defaults for optional fields
# ------------------------------------------------------------------------------
load_manifest "$MANIFEST_FILE" || exit 1

[[ -z "$SCRIPTS_REPO_URL" ]] && SCRIPTS_REPO_URL="$DEFAULT_SCRIPTS_REPO_URL"
[[ -z "$SCRIPTS_BRANCH" ]]   && SCRIPTS_BRANCH="$DEFAULT_SCRIPTS_BRANCH"

# ------------------------------------------------------------------------------
# 4. Validate mandatory fields and check for unreplaced template placeholders
# ------------------------------------------------------------------------------
MISSING=0
require_field PROJECT_NAME     "Set the new project folder name, e.g.: PROJECT_NAME = my_libero_reference_design"
require_field SCRIPTS_REPO_URL "Set a valid Git URL or leave empty for default: $DEFAULT_SCRIPTS_REPO_URL"
require_field SCRIPTS_BRANCH   "Set a valid branch/tag or leave empty for default: $DEFAULT_SCRIPTS_BRANCH"

if [[ "$MISSING" -ne 0 ]]; then
    echo "[ABORT] $MISSING field(s) missing or invalid in \"$MANIFEST_FILE\"." >&2
    exit 1
fi

if ! command -v git >/dev/null 2>&1; then
    echo "[ERROR] \"git\" was not found in PATH." >&2
    echo "[TIP  ] Install Git and verify \"git --version\" works in your terminal." >&2
    exit 1
fi

TARGET_REPO="$(resolve_target_path "$PROJECT_NAME")"
REPO_LEAF="$(basename "$TARGET_REPO")"

if [[ -e "$TARGET_REPO" && "$UPDATE_MODE" -eq 0 && "$FORCE_CFG" -eq 0 && "$TREE_ONLY" -eq 0 ]]; then
    echo "[ERROR] Target project directory \"$TARGET_REPO\" already exists." >&2
    echo "[TIP  ] Change PROJECT_NAME in \"$MANIFEST_FILE\", or pass --tree (create missing folders), --update (pull latest scripts), or --force-cfg (reset $CFG_DEST)." >&2
    exit 1
fi

echo "======================================================================"
echo " Manifest     : $MANIFEST_FILE"
echo " Project Repo : $TARGET_REPO"
echo " Subtree      : $SCRIPTS_REPO_URL ($SCRIPTS_BRANCH) -> $SCRIPTS_PREFIX"
echo " Config Copy  : $CFG_TEMPLATE_SRC -> $CFG_DEST"
echo "======================================================================"

mkdir -p "$TARGET_REPO" || exit 1
pushd "$TARGET_REPO" >/dev/null || exit 1

if [[ ! -d ".git" ]]; then
    echo "[GIT ] Initializing \"$REPO_LEAF\"..."
    git init || fail_in_repo $?
fi

if ! git rev-parse --verify HEAD >/dev/null 2>&1; then
    cat > ReadMe.md <<EOF || fail_in_repo $?
# $REPO_LEAF

1. Populate \`src/\` (HDL in \`src/hdl/\`, constraints in \`src/constraints/\`, SoftConsole projects in \`src/softconsole/\`, and \`*_recursive.tcl\` in \`src/\`).
2. Edit \`$CFG_DEST\` (set \`project.name\`, \`device\`, \`constraints\`, \`ext_repos\`, and \`softconsole\`).
3. Build everything headlessly (no GUI required): \`./build.sh\` (Linux) or \`build.bat\` (Windows).
4. Or run \`$SCRIPTS_PREFIX/LiberoProject.tcl\` inside Libero SoC.
5. Recreate empty folders after clone: \`./LiberoManifest.sh --tree\` (or \`LiberoManifest.bat --tree\`)
6. Update scripts: \`git subtree pull --prefix $SCRIPTS_PREFIX $SCRIPTS_REPO_URL $SCRIPTS_BRANCH --squash\`
7. Push scripts:   \`git subtree push --prefix $SCRIPTS_PREFIX $SCRIPTS_REPO_URL $SCRIPTS_BRANCH\`
EOF

    cat > build.bat <<EOF || fail_in_repo $?
@echo off
call "%~dp0${SCRIPTS_PREFIX//\//\\}\\run_build.bat" %*
exit /b %ERRORLEVEL%
EOF

    cat > build.sh <<'EOF' || fail_in_repo $?
#!/usr/bin/env bash
exec "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/scripts/run_build.sh" "$@"
EOF
    chmod +x build.sh || true

    cat > .gitignore <<EOF || fail_in_repo $?
build/
sc_workspace/
$SCRIPTS_PREFIX/pkgIndex.tcl
*.prjx
*.log
*.Log
BuildLog.txt
*.jou
*.dmp
src/component/
src/MSS/*.cxz
src/MSS/*.xml
src/MSS/*.html
src/softconsole/*/*-debug/
src/softconsole/*/*-release/
src/softconsole/*/Debug/
src/softconsole/*/Release/
*.bak
EOF

    git add ReadMe.md .gitignore build.bat build.sh || fail_in_repo $?
    git commit -m "Initial commit for $REPO_LEAF" || fail_in_repo $?
fi

if [[ ! -d "$SCRIPTS_PREFIX" ]]; then
    echo "[SUBTREE] Adding LiberoScripts into \"$SCRIPTS_PREFIX\"..."
    git subtree add --prefix "$SCRIPTS_PREFIX" "$SCRIPTS_REPO_URL" "$SCRIPTS_BRANCH" --squash || fail_in_repo $?
elif [[ "$UPDATE_MODE" -eq 1 ]]; then
    echo "[SUBTREE] Updating LiberoScripts in \"$SCRIPTS_PREFIX\"..."
    git subtree pull --prefix "$SCRIPTS_PREFIX" "$SCRIPTS_REPO_URL" "$SCRIPTS_BRANCH" --squash || fail_in_repo $?
fi

create_project_dirs || fail_in_repo $?

if [[ ! -f "$CFG_TEMPLATE_SRC" ]]; then
    echo "[ERROR] Template \"$CFG_TEMPLATE_SRC\" not found after pulling \"$SCRIPTS_PREFIX\"." >&2
    echo "[TIP  ] Verify \"$CFG_TEMPLATE_SRC\" exists in \"$SCRIPTS_REPO_URL\" ($SCRIPTS_BRANCH)." >&2
    fail_in_repo 1
fi

mkdir -p "$(dirname "$CFG_DEST")" || fail_in_repo $?
if [[ ! -f "$CFG_DEST" ]]; then
    cp "$CFG_TEMPLATE_SRC" "$CFG_DEST" || fail_in_repo $?
    echo "[COPY] Created \"$CFG_DEST\" from \"$CFG_TEMPLATE_SRC\""
elif [[ "$FORCE_CFG" -eq 1 ]]; then
    cp -p "$CFG_DEST" "${CFG_DEST}.bak" || true
    cp "$CFG_TEMPLATE_SRC" "$CFG_DEST" || fail_in_repo $?
    echo "[COPY] Reset \"$CFG_DEST\" from \"$CFG_TEMPLATE_SRC\" (backup: \"${CFG_DEST}.bak\")"
else
    echo "[SKIP] Kept existing \"$CFG_DEST\" (pass --force-cfg to overwrite)"
fi

popd >/dev/null || exit 1
echo "[DONE] Project repository \"$REPO_LEAF\" is ready."
exit 0