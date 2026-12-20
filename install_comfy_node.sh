#!/usr/bin/env bash
# Installs / updates the ComfyUI node NidAll/ComfyUI-Kandinsky-ImageSR2 into
# SwarmUI's built-in ComfyUI backend (and optionally into external ComfyUI
# folders configured in Data/Backends.fds). Only plain git clone / git pull.
set -euo pipefail

REPO_URL="https://github.com/NidAll/ComfyUI-Kandinsky-ImageSR2.git"
NODE_NAME="ComfyUI-Kandinsky-ImageSR2"

echo
echo "=== KandinskyImageSR: ComfyUI node installer ==="
echo

if ! command -v git >/dev/null 2>&1; then
    echo "[ERROR] git was not found. Install git, or clone manually:"
    echo "  $REPO_URL -> <SWARMUI_DIR>/dlbackend/comfy/ComfyUI/custom_nodes"
    exit 1
fi

is_swarm() { [ -d "$1/dlbackend/comfy/ComfyUI" ] || [ -f "$1/Data/Backends.fds" ]; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SWARM_DIR=""
CAND="$(cd "$SCRIPT_DIR/../../.." 2>/dev/null && pwd || true)"
if [ -n "$CAND" ] && is_swarm "$CAND"; then SWARM_DIR="$CAND"
elif is_swarm "$PWD"; then SWARM_DIR="$PWD"
else
    read -r -p "Enter your SwarmUI folder path: " CAND || true
    if [ -n "${CAND:-}" ] && is_swarm "$CAND"; then SWARM_DIR="$(cd "$CAND" && pwd)"; fi
fi
if [ -z "$SWARM_DIR" ]; then
    echo "[ERROR] Not a SwarmUI folder (no dlbackend/comfy/ComfyUI or Data/Backends.fds)."
    exit 1
fi
echo "SwarmUI folder: $SWARM_DIR"
echo

install_node() {
    local cn="$1/custom_nodes"
    mkdir -p "$cn"
    if [ -d "$cn/$NODE_NAME/.git" ]; then
        echo "    Updating: git pull --ff-only"
        git -C "$cn/$NODE_NAME" pull --ff-only
    elif [ -e "$cn/$NODE_NAME" ]; then
        echo "    [WARN] $cn/$NODE_NAME exists but is not a git folder - left untouched."
    else
        echo "    Installing: git clone $REPO_URL"
        git clone "$REPO_URL" "$cn/$NODE_NAME"
    fi
}

BUILTIN="$SWARM_DIR/dlbackend/comfy/ComfyUI"
if [ -f "$BUILTIN/main.py" ]; then
    echo "[1] Built-in ComfyUI backend: $BUILTIN"
    install_node "$BUILTIN"
else
    echo "[1] Built-in ComfyUI backend not found at $BUILTIN - skipped."
fi
echo

FDS="$SWARM_DIR/Data/Backends.fds"
if [ -f "$FDS" ]; then
    BUILTIN_REAL="$(cd "$BUILTIN" 2>/dev/null && pwd || echo "$BUILTIN")"
    grep -E '^[[:space:]]*StartScript:' "$FDS" 2>/dev/null | sed -E 's/^[[:space:]]*StartScript:[[:space:]]*//' | tr -d '\r' | while IFS= read -r script; do
        [ -z "$script" ] && continue
        ext_dir="$(dirname "$script")"
        [ -d "$ext_dir/custom_nodes" ] || continue
        ext_real="$(cd "$ext_dir" && pwd)"
        [ "$ext_real" = "$BUILTIN_REAL" ] && continue
        echo "[2] External ComfyUI backend found in Backends.fds: $ext_real"
        answer="N"
        read -r -p "Install/update $NODE_NAME there too? [y/N]: " answer </dev/tty || answer="N"
        case "$answer" in [Yy]*) install_node "$ext_real" ;; esac
        echo
    done
fi

echo "============================================================"
echo "Done. Now restart SwarmUI: Server -> Restart"
echo "Then check Server -> Logs for: KandinskyImageSR detected ComfyUI packs"
echo "============================================================"
