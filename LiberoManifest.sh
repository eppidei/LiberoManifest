#!/usr/bin/env bash
# ==============================================================================
# LiberoManifest.sh — Standalone Multi-Repo & Workspace Bootstrapper (Linux)
# Usage:
#   ./LiberoManifest.sh [sync|init|status] [--force-cfg] [--manifest <file>]
# ==============================================================================
set -euo pipefail

ACTION="sync"
FORCE_CFG=0
MANIFEST_OVERRIDE=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        sync)        ACTION="sync"; shift ;;
        init)        ACTION="init"; shift ;;
        status)      ACTION="status"; shift ;;
        --force-cfg) FORCE_CFG=1; shift ;;
        --manifest)  MANIFEST_OVERRIDE="${2:-}"; shift 2 ;;
        -h|--help)
            echo "Usage: $(basename "$0") [sync|init|status] [--force-cfg] [--manifest <path>]"
            echo "  sync   (default) Ensure local Git, sync REPO entries, copy missing templates"
            echo "  init   Detach from LiberoManifest template remote (if cloned) & run sync"
            echo "  status Show git status of workspace root and all manifest REPO entries"
            exit 0
            ;;
        *)
            echo "[ERROR] Unknown argument: $1" >&2
            exit 1
            ;;
    esac
done

WORKSPACE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [[ -n "$MANIFEST_OVERRIDE" ]]; then
    MANIFEST_FILE="$MANIFEST_OVERRIDE"
elif [[ -f "$WORKSPACE_ROOT/LiberoManifest.cfg" ]]; then
    MANIFEST_FILE="$WORKSPACE_ROOT/LiberoManifest.cfg"
else
    echo "[ERROR] Manifest file 'LiberoManifest.cfg' not found in '$WORKSPACE_ROOT'." >&2
    exit 1
fi

trim() {
    local var="$*"
    var="${var#"${var%%[![:space:]]*}"}"
    var="${var%"${var##*[![:space:]]}"}"
    printf '%s' "$var"
}

to_upper() {
    printf '%s' "$1" | tr '[:lower:]' '[:upper:]'
}

to_lower() {
    printf '%s' "$1" | tr '[:upper:]' '[:lower:]'
}

normalize_rel_path() {
    local p="${1//\\//}"
    p="${p#/}"
    p="${p%/}"
    printf '%s' "$p"
}

ensure_local_git_repo() {
    if ! command -v git >/dev/null 2>&1; then
        echo "[ERROR] 'git' is required but was not found in PATH." >&2
        exit 1
    fi

    if [[ -d "$WORKSPACE_ROOT/.git" ]]; then
        local origin_url=""
        origin_url="$(git -C "$WORKSPACE_ROOT" remote get-url origin 2>/dev/null || true)"
        local origin_lc
        origin_lc="$(to_lower "$origin_url")"

        if [[ "$ACTION" == "init" ]] && [[ "$origin_lc" == *liberomanifest* ]]; then
            echo "[GIT ] Detaching workspace from template repository ($origin_url)"
            rm -rf "$WORKSPACE_ROOT/.git"
            git -C "$WORKSPACE_ROOT" init
        elif [[ "$origin_lc" == *liberomanifest* ]]; then
            echo "[WARN] Workspace Git 'origin' still points to '$origin_url'."
            echo "       Run './$(basename "$0") init' if starting a new FPGA project repository."
        fi
    else
        echo "[GIT ] Initializing new local Git repository in '$WORKSPACE_ROOT'"
        git -C "$WORKSPACE_ROOT" init
    fi
}

append_gitignore_entry() {
    local entry="$1"
    local gi="$WORKSPACE_ROOT/.gitignore"
    touch "$gi"
    if ! grep -Fxq "$entry" "$gi"; then
        printf '%s\n' "$entry" >> "$gi"
    fi
}

ensure_gitignore() {
    local gi="$WORKSPACE_ROOT/.gitignore"
    local created=0
    if [[ ! -f "$gi" ]]; then
        created=1
        printf '# Libero SoC generated project & build artifacts\n' > "$gi"
    fi

    local default_entries=(
        "build/"
        "*.prjx"
        "*.log"
        "*.Log"
        "BuildLog.txt"
        "*.jou"
        "*.dmp"
        "src/MSS/*.cxz"
        "src/MSS/*.xml"
        "src/MSS/*.html"
        "*.bak"
    )
    for item in "${default_entries[@]}"; do
        append_gitignore_entry "$item"
    done

    if [[ "$created" -eq 1 ]]; then
        echo "[INIT] Created '.gitignore' with Libero SoC ignore rules"
    fi
}

checkout_ref() {
    local repo_dir="$1"
    local ref="$2"
    local do_merge="$3"

    if git -C "$repo_dir" show-ref --verify --quiet "refs/remotes/origin/$ref"; then
        if git -C "$repo_dir" show-ref --verify --quiet "refs/heads/$ref"; then
            git -C "$repo_dir" checkout "$ref"
        else
            git -C "$repo_dir" checkout -b "$ref" --track "origin/$ref"
        fi
        if [[ "$do_merge" -eq 1 ]]; then
            git -C "$repo_dir" merge --ff-only "origin/$ref"
        fi
    elif git -C "$repo_dir" show-ref --verify --quiet "refs/tags/$ref"; then
        git -C "$repo_dir" checkout "tags/$ref"
    else
        git -C "$repo_dir" checkout "$ref"
    fi
}

sync_repo() {
    local rel_path
    rel_path="$(normalize_rel_path "$1")"
    local repo_url="$2"
    local ref="$3"

    if [[ -z "$rel_path" || -z "$repo_url" ]]; then
        echo "[ERROR] Invalid REPO directive (path='$1', url='$repo_url')" >&2
        exit 1
    fi

    local abs_path="$WORKSPACE_ROOT/$rel_path"
    append_gitignore_entry "${rel_path}/"

    if [[ -d "$abs_path/.git" ]]; then
        echo "[REPO] Checking existing repository: $rel_path"
        if [[ -n "$(git -C "$abs_path" status --porcelain)" ]]; then
            echo "[WARN] Uncommitted changes in '$rel_path'; skipping update to protect local edits."
            return 0
        fi
        git -C "$abs_path" fetch --prune --tags origin
        if [[ -n "$ref" ]]; then
            checkout_ref "$abs_path" "$ref" 1
        else
            local cur_branch=""
            cur_branch="$(git -C "$abs_path" symbolic-ref --quiet --short HEAD 2>/dev/null || true)"
            if [[ -n "$cur_branch" ]] && git -C "$abs_path" show-ref --verify --quiet "refs/remotes/origin/$cur_branch"; then
                git -C "$abs_path" merge --ff-only "origin/$cur_branch"
            fi
        fi
    else
        if [[ -d "$abs_path" ]] && [[ -n "$(ls -A "$abs_path" 2>/dev/null)" ]]; then
            echo "[WARN] Directory '$rel_path' already exists and is non-empty; skipping clone."
            return 0
        fi
        echo "[REPO] Cloning '$repo_url' -> '$rel_path' (ref: ${ref:-default})"
        mkdir -p "$(dirname "$abs_path")"
        git clone "$repo_url" "$abs_path"
        if [[ -n "$ref" ]]; then
            checkout_ref "$abs_path" "$ref" 0
        fi
    fi
}

copy_entry() {
    local src_rel
    local dst_rel
    local mode
    src_rel="$(normalize_rel_path "$1")"
    dst_rel="$(normalize_rel_path "$2")"
    mode="$(to_lower "${3:-once}")"

    local src_abs="$WORKSPACE_ROOT/$src_rel"
    local dst_abs="$WORKSPACE_ROOT/$dst_rel"

    if [[ ! -f "$src_abs" ]]; then
        echo "[ERROR] Template/source file not found: '$src_abs' (verify its REPO cloned cleanly)" >&2
        exit 1
    fi

    mkdir -p "$(dirname "$dst_abs")"

    if [[ -f "$dst_abs" ]]; then
        if [[ "$mode" == "always" ]] || [[ "$FORCE_CFG" -eq 1 ]]; then
            cp -p "$dst_abs" "${dst_abs}.bak"
            cp "$src_abs" "$dst_abs"
            echo "[COPY] Refreshed '$dst_rel' from '$src_rel' (previous file backed up to '${dst_rel}.bak')"
        else
            echo "[SKIP] '$dst_rel' already exists (kept existing file; pass --force-cfg to reset)"
        fi
    else
        cp "$src_abs" "$dst_abs"
        echo "[COPY] Initialized '$dst_rel' from '$src_rel'"
    fi
}

echo "======================================================================"
echo " LiberoManifest [$ACTION]"
echo " Workspace : $WORKSPACE_ROOT"
echo " Manifest  : $MANIFEST_FILE"
echo "======================================================================"

if [[ "$ACTION" == "status" ]]; then
    if [[ -d "$WORKSPACE_ROOT/.git" ]]; then
        echo "--- [ROOT] . ---"
        git -C "$WORKSPACE_ROOT" status -sb
    fi
    while IFS= read -r -u 3 raw_line || [[ -n "$raw_line" ]]; do
        line="${raw_line%$'\r'}"
        trimmed="$(trim "$line")"
        [[ -z "$trimmed" || "${trimmed:0:1}" == "#" ]] && continue
        IFS='|' read -r kind f1 _ <<< "$trimmed"
        kind="$(to_upper "$(trim "$kind")")"
        if [[ "$kind" == "REPO" ]]; then
            rel_p="$(normalize_rel_path "$(trim "${f1:-}")")"
            if [[ -d "$WORKSPACE_ROOT/$rel_p/.git" ]]; then
                echo "--- [REPO] $rel_p ---"
                git -C "$WORKSPACE_ROOT/$rel_p" status -sb
            else
                echo "--- [REPO] $rel_p [not cloned] ---"
            fi
        fi
    done 3< "$MANIFEST_FILE"
    exit 0
fi

ensure_local_git_repo
ensure_gitignore

# Pass 1: Clone/sync REPO entries (FD 3 keeps stdin free for git/ssh prompts)
while IFS= read -r -u 3 raw_line || [[ -n "$raw_line" ]]; do
    line="${raw_line%$'\r'}"
    trimmed="$(trim "$line")"
    [[ -z "$trimmed" || "${trimmed:0:1}" == "#" ]] && continue
    IFS='|' read -r kind f1 f2 f3 _ <<< "$trimmed"
    kind="$(to_upper "$(trim "$kind")")"
    if [[ "$kind" == "REPO" ]]; then
        sync_repo "$(trim "${f1:-}")" "$(trim "${f2:-}")" "$(trim "${f3:-}")"
    fi
done 3< "$MANIFEST_FILE"

# Pass 2: Execute COPY rules (e.g. scripts/BuildCfgTemplate.tcl -> src/BuildCfg.tcl)
while IFS= read -r -u 3 raw_line || [[ -n "$raw_line" ]]; do
    line="${raw_line%$'\r'}"
    trimmed="$(trim "$line")"
    [[ -z "$trimmed" || "${trimmed:0:1}" == "#" ]] && continue
    IFS='|' read -r kind f1 f2 f3 _ <<< "$trimmed"
    kind="$(to_upper "$(trim "$kind")")"
    case "$kind" in
        REPO) ;;
        COPY)
            copy_entry "$(trim "${f1:-}")" "$(trim "${f2:-}")" "$(trim "${f3:-once}")"
            ;;
        *)
            echo "[ERROR] Unknown manifest directive '$kind' in line: $trimmed" >&2
            exit 1
            ;;
    esac
done 3< "$MANIFEST_FILE"

echo "======================================================================"
echo " Workspace ready:"
echo "   1. Edit 'src/BuildCfg.tcl'"
echo "   2. Export *_recursive.tcl into 'src/'"
echo "   3. Run 'scripts/LiberoProject.tcl' in Libero (builds full src/ tree)"
echo "======================================================================"