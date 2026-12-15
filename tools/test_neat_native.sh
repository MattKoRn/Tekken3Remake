#!/usr/bin/env bash
# Runs only synthetic smoke fixtures. No converted game assets or real brains.
set -euo pipefail
if [[ $# -ne 1 ]]; then
  echo "Usage: bash tools/test_neat_native.sh /path/to/godot" >&2
  exit 2
fi
godot="$(realpath "$1")"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ ! -x "$godot" ]]; then
  echo "Godot executable not found" >&2
  exit 2
fi
version="$("$godot" --version)"
if [[ ! "$version" =~ ^4\.8(\.[0-9]+)?\.stable\.official ]]; then
  echo "Expected Godot 4.8 stable; found $version" >&2
  exit 2
fi
# An isolated copy prevents importing over the user's project cache.
# No imported ROM data or runtime save data is copied.
scratch="$(mktemp -d)"
trap 'rm -rf -- "$scratch"' EXIT
mkdir -p "$scratch/project" "$scratch/home" "$scratch/data" "$scratch/config" "$scratch/cache"
export HOME="$scratch/home"
export XDG_DATA_HOME="$scratch/data"
export XDG_CONFIG_HOME="$scratch/config"
export XDG_CACHE_HOME="$scratch/cache"
# Only tracked source files, with no repository metadata, assets or saves.
git -C "$root" ls-files -z remake/ | while IFS= read -r -d '' file; do
  case "$file" in
    remake/imported/*|remake/.godot/*|*.brain|*neat_brain*|*neat_checkpoint*|*neat_loot_v1.json*) continue ;;
  esac
  relative="${file#remake/}"
  mkdir -p "$scratch/project/$(dirname "$relative")"
  cp -- "$root/$file" "$scratch/project/$relative"
done
# Project's optional converted icon is not present in a clean checkout.
# Remove this reference only in the disposable copy.
sed -i '/^config\/icon="res:\/\/imported\/icon.png"$/d' "$scratch/project/project.godot"
run_godot() {
  local log="$1"
  shift
  "$godot" --headless --path "$scratch/project" --rendering-method gl_compatibility "$@" 2>&1 | tee "$log"
  if grep -Eiq 'SCRIPT ERROR:|Parse Error:|Failed to load script' "$log"; then
    echo "Native script error in $log" >&2
    return 1
  fi
}
run_godot "$scratch/import.log" --editor --import
run_godot "$scratch/neat.log" --script res://tests/neat_smoke.gd
grep -Fq 'NEAT smoke checks passed' "$scratch/neat.log"
run_godot "$scratch/loot.log" --script res://tests/neat_loot_smoke.gd
grep -Fq 'NEAT loot smoke: 0 failures' "$scratch/loot.log"
echo "Both native NEAT smoke tests passed in isolated scratch directories."
