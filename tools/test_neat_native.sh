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
# Keep diagnostics outside the disposable project on failures, even when
# the caller did not explicitly configure NEAT_LOG_DIR.
log_dir=""
auto_logs=0
cleanup() {
  local status=$?
  rm -rf -- "$scratch"
  if [[ -n "$log_dir" ]]; then
    if [[ "$status" -eq 0 && "$auto_logs" -eq 1 ]]; then
      rm -rf -- "$log_dir"
    elif [[ "$status" -ne 0 ]]; then
      echo "Native diagnostics retained at: $log_dir" >&2
    fi
  fi
}
trap cleanup EXIT
if [[ -n "${NEAT_LOG_DIR:-}" ]]; then
  mkdir -p "$NEAT_LOG_DIR"
  log_dir="$(realpath "$NEAT_LOG_DIR")"
else
  log_dir="$(mktemp -d "${TMPDIR:-/tmp}/neat-native-logs.XXXXXXXX")"
  auto_logs=1
fi
mkdir -p "$scratch/project" "$scratch/home" "$scratch/data" "$scratch/config" "$scratch/cache"
export HOME="$scratch/home"
export XDG_DATA_HOME="$scratch/data"
export XDG_CONFIG_HOME="$scratch/config"
export XDG_CACHE_HOME="$scratch/cache"
# Only tracked source files, with no repository metadata, assets or saves.
git -C "$root" ls-files -z remake/ | while IFS= read -r -d '' file; do
  case "$file" in
    remake/imported/*|remake/.godot/*|*.brain|*neat_brain*|*neat_selector*|*neat_checkpoint*|*neat_population*.dat*|*neat_loot_v1.json*) continue ;;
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
  if ! "$godot" --headless --path "$scratch/project" --rendering-method gl_compatibility "$@" 2>&1 | tee "$log"; then
    echo "Godot failed: $* (log: $log)" >&2
    return 1
  fi
  if grep -Eiq 'SCRIPT ERROR:|Parse Error:|Compile Error:|Failed to load script|Failed to compile|Warning treated as error' "$log"; then
    echo "Native script error in $log" >&2
    return 1
  fi
}
diagnose() {
  local script failures=0
  for script in core/ai/neat_value.gd core/ai/neat_trial.gd core/ai/neat_population.gd core/ai/neat_fighter_context.gd core/ai/neat_opponent_model.gd core/ai/neat_fighter_selector.gd app/neat_opponent.gd app/neat_checkpoint_health.gd app/neat_loot.gd app/neat_arcade.gd app/neat_headless.gd app/neat_arcade_headless.gd tests/neat_smoke.gd tests/neat_loot_smoke.gd; do
    if ! run_godot "$log_dir/check-$(basename "$script" .gd).log" --check-only --script "res://$script"; then
      echo "Failing dependency: $script" >&2
      failures=$((failures + 1))
      if [[ "$failures" -ge 4 ]]; then break; fi
    fi
  done
}
if ! run_godot "$log_dir/import.log" --editor --import; then
  diagnose
  exit 1
fi
if ! run_godot "$log_dir/neat.log" --script res://tests/neat_smoke.gd || ! grep -Fq 'NEAT smoke checks passed' "$log_dir/neat.log"; then
  diagnose
  exit 1
fi
if ! run_godot "$log_dir/loot.log" --script res://tests/neat_loot_smoke.gd || ! grep -Fq 'NEAT loot smoke: 0 failures' "$log_dir/loot.log"; then
  diagnose
  exit 1
fi
# A fresh recovery report must not create or alter any brain file.
mkdir -p "$scratch/recovery"
if ! run_godot "$log_dir/health.log" --quit-after 120 --script res://app/neat_checkpoint_health.gd -- "--neat-save-dir=$scratch/recovery" || ! grep -Fq 'NEAT_HEALTH_OK:' "$log_dir/health.log"; then
  exit 1
fi
if [[ -n "$(find "$scratch/recovery" -mindepth 1 -print -quit)" ]]; then
  echo "Read-only checkpoint inspection wrote into the fixture directory" >&2
  exit 1
fi
echo "Both native NEAT smoke tests and read-only recovery preflight passed in isolated scratch directories."
