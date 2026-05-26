#!/usr/bin/env bash
#
# clear_godot_cache.sh
#
# Removes Godot editor cache files that accumulate stale entries when
# GDScript files are renamed or deleted outside the editor.
# Run this before opening the editor or running the game if you see
# "Resource file not found" or class-name resolution errors.
#
# Usage:
#   ./tools/clear_godot_cache.sh           # wipe cache, no re-import
#   ./tools/clear_godot_cache.sh --import  # wipe cache + rebuild assets
#   ./tools/clear_godot_cache.sh --full    # aggressive wipe (slower rebuild)
#

set -e

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="${GODOT_PATH:-/usr/lib/godot-mono/godot.linuxbsd.editor.x86_64.mono}"
MODE="${1:-fast}"

cd "$PROJECT_DIR"

case "$MODE" in
  fast|"")
    echo "[clear_godot_cache] Removing editor filesystem caches..."
    rm -f .godot/editor/filesystem_cache10
    rm -f .godot/editor/filesystem_update4
    rm -f .godot/global_script_class_cache.cfg
    echo "[clear_godot_cache] Done. Godot will rebuild caches on next startup."
    ;;

  --import)
    echo "[clear_godot_cache] Removing editor filesystem caches..."
    rm -f .godot/editor/filesystem_cache10
    rm -f .godot/editor/filesystem_update4
    rm -f .godot/global_script_class_cache.cfg
    echo "[clear_godot_cache] Re-importing assets (headless)..."
    "$GODOT" --headless --path "$PROJECT_DIR" --import
    echo "[clear_godot_cache] Re-import complete."
    ;;

  --full)
    echo "[clear_godot_cache] FULL wipe: removing all .godot/editor caches..."
    rm -rf .godot/editor
    rm -f .godot/global_script_class_cache.cfg
    rm -f .godot/uid_cache.bin
    echo "[clear_godot_cache] Re-importing assets (headless)..."
    "$GODOT" --headless --path "$PROJECT_DIR" --import
    echo "[clear_godot_cache] Full rebuild complete."
    ;;

  *)
    echo "Usage: $0 [--import | --full]"
    echo ""
    echo "  (no args)   Fast wipe: remove filesystem caches only."
    echo "  --import    Fast wipe + headless re-import of all assets."
    echo "  --full      Aggressive wipe of all editor caches + re-import."
    exit 1
    ;;
esac
