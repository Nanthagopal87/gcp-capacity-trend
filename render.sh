#!/usr/bin/env bash
# Render sql/*.sql into out/*.sql by replacing ${NAME} placeholders with values from config.env.
# Usage: ./render.sh [config.env]      (bash + sed; works in Cloud Shell, Linux, macOS, Git Bash)
set -euo pipefail
cd "$(dirname "$0")"
cfg="${1:-config.env}"
[ -f "$cfg" ] || { echo "$cfg not found: copy config.example.env to config.env and fill it in" >&2; exit 1; }

declare -A val
while IFS= read -r line || [ -n "$line" ]; do
  line="${line%$'\r'}"
  [[ -z "${line// }" || "$line" =~ ^[[:space:]]*# ]] && continue
  key="$(echo "${line%%=*}" | xargs)"; value="$(echo "${line#*=}" | xargs)"
  [[ -z "$value" || "$value" == *"<"* ]] && { echo "fill $key in $cfg first" >&2; exit 1; }
  val["$key"]="$value"
done < "$cfg"

mkdir -p out
status=0
for src in sql/*.sql; do
  text="$(cat "$src")"
  for key in "${!val[@]}"; do
    esc="$(printf '%s' "${val[$key]}" | sed 's/[&|\\]/\\&/g')"
    text="$(printf '%s' "$text" | sed "s|\${$key}|$esc|g")"
  done
  if grep -qE '\$\{[A-Z0-9_]+\}' <<<"$text"; then
    echo "$(basename "$src"): unfilled $(grep -oE '\$\{[A-Z0-9_]+\}' <<<"$text" | sort -u | tr '\n' ' ')" >&2
    status=1; continue
  fi
  printf '%s\n' "$text" > "out/$(basename "$src")"
  echo "rendered out/$(basename "$src")"
done
exit $status
