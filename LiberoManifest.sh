#!/usr/bin/env bash
# ==============================================================================
# LiberoManifest.sh — Create a Libero Project Git Repo + LiberoScripts Subtree
# All configuration values MUST be defined in LiberoManifest.cfg (no defaults)
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MANIFEST_FILE="$PWD/LiberoManifest.cfg"
[[ ! -f "$MANIFEST_FILE" && -f "$SCRIPT_DIR/LiberoManifest.cfg" ]] && MANIFEST_FILE="$SCRIPT_DIR/LiberoManifest.cfg"

# Zero built-in defaults: every value must come from LiberoManifest.cfg
PROJECT_NAME=""
SCRIPTS_REPO_URL=""
SCRIPTS_BRANCH=""
SCRIPTS_PREFIX=""
CFG_TEMPLATE_SRC=""
CFG_DEST=""

FORCE_CFG=0
UPDATE_MODE=0
SHOW_HELP=0

trim() {
    local s="$*"
    s="${s#"${s%%[![:space:]]*}"}"
    s="${s%"${s##*[![:space:]]}"}"
    s="${s#\"}"; s="${s%\"}"
    printf '%s' "$s"
}

show_help() {
    cat <<EOF
Usage:
  $(basename "$0") [--manifest <File>] [--update] [--force-cfg]

Options:
  -m, --manifest <File>  Path to configuration file (default: ./LiberoManifest.cfg)
  --update               Pull latest LiberoScripts subtree in an existing project repo
  --force-cfg            Overwrite CFG_DEST from CFG_TEMPLATE_SRC (creates .bak backup)
  -h, --help             Show this help message and exit

Mandatory keys in LiberoManifest.cfg:
  PROJECT_NAME, SCRIPTS_REPO_URL, SCRIPTS_BRANCH, SCRIPTS_PREFIX, CFG_TEMPLATE_SRC, CFG_DEST
EOF
}

# 1. Parse operational CLI flags only
while [[ $# -gt 0 ]]; do
    case "$1" in
        -h|--help|help) SHOW_HELP=1; shift ;;
        --force-cfg)    FORCE_CFG=1; shift ;;
        --update)       UPDATE_MODE=1; shift ;;
        -m|-manifest|--manifest)
            if [[ $# -lt 2 || -z "${2:-}" ]]; then
                echo "[ERROR] Missing file path after '$1'." >&2
                echo "[TIP  ] Pass a valid config file, e.g.: $(basename "$0") --manifest ./LiberoManifest.cfg" >&2
                exit 1
            fi
            MANIFEST_FILE="$2"
            shift 2
            ;;
        *)
            echo "[ERROR] Unsupported command-line argument '$1'." >&2
            echo "[TIP  ] Project and repository settings must be set inside 'LiberoManifest.cfg' (run with --help for options)." >&2
            exit 1
            ;;
    esac
done

[[ $SHOW_HELP -eq 1 ]] && { show_help; exit 0; }

# 2. Enforce presence of LiberoManifest.cfg
if [[ ! -f "$MANIFEST_FILE" ]]; then
    echo "[ERROR] Configuration file not found: '$MANIFEST_FILE'" >&2
    echo "[TIP  ] Copy 'LiberoManifest.cfg' to '$PWD/LiberoManifest.cfg' (or pass --manifest <path>) and fill all mandatory fields." >&2
    exit 1
fi

# 3. Parse LiberoManifest.cfg
while IFS= read -r raw_line || [[ -n "$raw_line" ]]; do
    line="${raw_line%$'\r'}"
    line="${line%%#*}"
    line="$(trim "$line")"
    [[ -z "$line" ]] && continue

    if [[ "$line" != *"="* || "${line:0:1}" == "=" ]]; then
        echo "[ERROR] Invalid syntax in '$MANIFEST_FILE': '$line'" >&2
        echo "[TIP  ] Every setting must use 'KEY = VALUE' format (e.g., PROJECT_NAME = my_project)." >&2
        exit 1
    fi

    k="$(trim "${line%%=*}")"
    v="$(trim "${line#*=}")"
    case "${k^^}" in
        PROJECT_NAME)     PROJECT_NAME="$v" ;;
        SCRIPTS_REPO_URL) SCRIPTS_REPO_URL="$v" ;;
        SCRIPTS_BRANCH)   SCRIPTS_BRANCH="$v" ;;
        SCRIPTS_PREFIX)   SCRIPTS_PREFIX="$v" ;;
        CFG_TEMPLATE_SRC) CFG_TEMPLATE_SRC="$v" ;;
        CFG_DEST)         CFG_DEST="$v" ;;
        *)
            echo "[WARN ] Unknown key '$k' in '$MANIFEST_FILE' (ignored)." >&2
            echo "[TIP  ] Valid keys: PROJECT_NAME, SCRIPTS_REPO_URL, SCRIPTS_BRANCH, SCRIPTS_PREFIX, CFG_TEMPLATE_SRC, CFG_DEST" >&2
            ;;
    esac
done < "$MANIFEST_FILE"

# 4. Validate all mandatory fields with actionable tips
MISSING=0
require_field() {
    local name="$1" val="$2" tip="$3"
    if [[ -z "$val" ]]; then
        echo "[ERROR] Missing mandatory field '$name' in '$MANIFEST_FILE'." >&2
        echo "[TIP  ] $tip" >&2
        MISSING=$((MISSING + 1))
    elif [[ "$val" == *"<"* || "$val" == *">"* ]]; then
        echo "[ERROR] Field '$name' in '$MANIFEST_FILE' still contains a placeholder ('$val')." >&2
        echo "[TIP  ] Replace the '<...>' placeholder. $tip" >&2
        MISSING=$((MISSING + 1))
    fi
}

require_field "PROJECT_NAME"     "$PROJECT_NAME"     "Set the new project folder name, e.g.: PROJECT_NAME = ode_reference_design"
require_field "SCRIPTS_REPO_URL" "$SCRIPTS_REPO_URL" "Set the LiberoScripts Git URL, e.g.: SCRIPTS_REPO_URL = https://github.com/my-org/LiberoScripts.git"
require_field "SCRIPTS_BRANCH"   "$SCRIPTS_BRANCH"   "Set the branch or tag to pull, e.g.: SCRIPTS_BRANCH = main"
require_field "SCRIPTS_PREFIX"   "$SCRIPTS_PREFIX"   "Set the target subtree folder inside the project, e.g.: SCRIPTS_PREFIX = scripts"
require_field "CFG_TEMPLATE_SRC" "$CFG_TEMPLATE_SRC" "Set the template source path, e.g.: CFG_TEMPLATE_SRC = scripts/BuildCfgTemplate.tcl"
require_field "CFG_DEST"         "$CFG_DEST"         "Set the config destination path, e.g.: CFG_DEST = src/BuildCfg.tcl"

if [[ $MISSING -gt 0 ]]; then
    echo "[ABORT] $MISSING mandatory field(s) missing or invalid in '$MANIFEST_FILE'." >&2
    exit 1
fi

if ! command -v git >/dev/null 2>&1; then
    echo "[ERROR] 'git' was not found in PATH." >&2
    echo "[TIP  ] Install Git and verify 'git --version' works in your terminal." >&2
    exit 1
fi

SCRIPTS_PREFIX="${SCRIPTS_PREFIX//\\//}"
SCRIPTS_PREFIX="${SCRIPTS_PREFIX#/}"
SCRIPTS_PREFIX="${SCRIPTS_PREFIX%/}"

if [[ -e "$PROJECT_NAME" && $UPDATE_MODE -eq 0 && $FORCE_CFG -eq 0 ]]; then
    echo "[ERROR] Target project directory '$PROJECT_NAME' already exists." >&2
    echo "[TIP  ] Change PROJECT_NAME in '$MANIFEST_FILE', or pass --update (to pull latest scripts) / --force-cfg (to reset '$CFG_DEST')." >&2
    exit 1
fi

REPO_LEAF="$(basename "$PROJECT_NAME")"
echo "======================================================================"
echo " Manifest     : $MANIFEST_FILE"
echo " Project Repo : $PWD/$PROJECT_NAME"
echo " Subtree      : $SCRIPTS_REPO_URL ($SCRIPTS_BRANCH) -> $SCRIPTS_PREFIX"
echo " Config Copy  : $CFG_TEMPLATE_SRC -> $CFG_DEST"
echo "======================================================================"

mkdir -p "$PROJECT_NAME"
(
    cd "$PROJECT_NAME"
    if [[ ! -d ".git" ]]; then
        echo "[GIT ] Initializing '$REPO_LEAF'..."
        git init
    fi

    if ! git rev-parse --verify HEAD >/dev/null 2>&1; then
        cat > ReadMe.md <<EOF
# $REPO_LEAF

1. Edit \`$CFG_DEST\` (set \`project.name\`, \`device\`, and \`constraints`^).
2. Export \`*_recursive.tcl\` from Libero into \`src/\`.
3. Run \`$SCRIPTS_PREFIX/LiberoProject.tcl\` in Libero SoC.
4. Update scripts: \`git subtree pull --prefix $SCRIPTS_PREFIX $SCRIPTS_REPO_URL $SCRIPTS_BRANCH --squash\`
5. Push scripts:   \`git subtree push --prefix $SCRIPTS_PREFIX $SCRIPTS_REPO_URL $SCRIPTS_BRANCH\`
EOF

        cat > .gitignore <<EOF
build/
${SCRIPTS_PREFIX}/pkgIndex.tcl
*.prjx
*.log
*.Log
BuildLog.txt
*.jou
*.dmp
src/MSS/*.cxz
src/MSS/*.xml
src/MSS/*.html
*.bak
EOF
        git add ReadMe.md .gitignore
        git commit -m "Initial commit for $REPO_LEAF"
    fi

    if [[ ! -d "$SCRIPTS_PREFIX" ]]; then
        echo "[SUBTREE] Adding LiberoScripts into '$SCRIPTS_PREFIX'..."
        git subtree add --prefix "$SCRIPTS_PREFIX" "$SCRIPTS_REPO_URL" "$SCRIPTS_BRANCH" --squash
    elif [[ $UPDATE_MODE -eq 1 ]]; then
        echo "[SUBTREE] Updating LiberoScripts in '$SCRIPTS_PREFIX'..."
        git subtree pull --prefix "$SCRIPTS_PREFIX" "$SCRIPTS_REPO_URL" "$SCRIPTS_BRANCH" --squash
    fi

    if [[ ! -f "$CFG_TEMPLATE_SRC" ]]; then
        echo "[ERROR] Template '$CFG_TEMPLATE_SRC' not found after pulling '$SCRIPTS_PREFIX'." >&2
        echo "[TIP  ] Verify 'CFG_TEMPLATE_SRC' in '$MANIFEST_FILE' and ensure the template is committed to '$SCRIPTS_REPO_URL' ($SCRIPTS_BRANCH)." >&2
        exit 1
    fi

    mkdir -p "$(dirname "$CFG_DEST")"
    if [[ ! -f "$CFG_DEST" ]]; then
        cp "$CFG_TEMPLATE_SRC" "$CFG_DEST"
        echo "[COPY] Created '$CFG_DEST' from '$CFG_TEMPLATE_SRC'"
    elif [[ $FORCE_CFG -eq 1 ]]; then
        cp -p "$CFG_DEST" "${CFG_DEST}.bak"
        cp "$CFG_TEMPLATE_SRC" "$CFG_DEST"
        echo "[COPY] Reset '$CFG_DEST' from '$CFG_TEMPLATE_SRC' (backup: '${CFG_DEST}.bak')"
    else
        echo "[SKIP] Kept existing '$CFG_DEST' (pass --force-cfg to overwrite)"
    fi
)
echo "[DONE] Project repository '$REPO_LEAF' is ready."