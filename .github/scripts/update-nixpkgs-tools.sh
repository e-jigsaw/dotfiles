#!/usr/bin/env bash
# nixpkgs の input を更新して、版が変わったツールを Markdown の表で stdout に出す。
# 版が変わらなかった flake の flake.lock は元に戻す。
set -euo pipefail

# flake|system|表示名|attribute
tools=(
  "darwin/.config/nix-darwin|aarch64-darwin|pi-coding-agent (tau)|pi-coding-agent"
  "darwin/.config/nix-darwin|aarch64-darwin|codex|codex"
  "linux|x86_64-linux|claude-code|claude-code"
)

cd "$(dirname "$0")/../.."

version() { # flake system attr
  local v
  v=$(nix eval --raw --inputs-from "./$1" "nixpkgs#legacyPackages.$2.$3.version") || return 1
  if [ -z "$v" ]; then
    echo "版が空: $1 $3" >&2
    return 1
  fi
  printf '%s' "$v"
}

flakes=()
for tool in "${tools[@]}"; do
  flake=${tool%%|*}
  case " ${flakes[*]-} " in
    *" $flake "*) ;;
    *) flakes+=("$flake") ;;
  esac
done

backup=$(mktemp)
trap 'rm -f "$backup"' EXIT

rows=""
for flake in "${flakes[@]}"; do
  old=()
  for i in "${!tools[@]}"; do
    IFS='|' read -r f system _ attr <<<"${tools[i]}"
    [ "$f" = "$flake" ] || continue
    old[i]=$(version "$f" "$system" "$attr")
  done

  cp "$flake/flake.lock" "$backup"
  nix flake update nixpkgs --flake "./$flake" >&2

  changed=""
  for i in "${!tools[@]}"; do
    IFS='|' read -r f system name attr <<<"${tools[i]}"
    [ "$f" = "$flake" ] || continue
    new=$(version "$f" "$system" "$attr")
    if [ "$new" != "${old[i]}" ]; then
      rows+="| $name | ${old[i]} | $new |"$'\n'
      changed=1
    fi
  done
  [ -n "$changed" ] || cp "$backup" "$flake/flake.lock"
done

if [ -n "$rows" ]; then
  printf '| ツール | 今 | 新 |\n|---|---|---|\n%s' "$rows"
fi
