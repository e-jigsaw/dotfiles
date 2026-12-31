#!/usr/bin/env bash
# nixpkgs の input を更新して、版が変わったパッケージを Markdown の表で stdout に出す。
# 版が変わらなかった flake の flake.lock は元に戻す。
set -euo pipefail

cd "$(dirname "$0")/../.."

pick='p: { name = p.pname or p.name; version = p.version or ""; }'

# 設定に入っているパッケージの名前と版を JSON で出す。
# nixvim のパッケージには版が無いので、neovim-unwrapped を足す。
# CI は darwin の設定を Linux で評価するので、IFD は禁止する。
packages() { # flake
  local installable apply json
  case $1 in
    darwin/.config/nix-darwin)
      installable="./$1#darwinConfigurations"
      apply="c: map ($pick) (builtins.concatMap (h: h.config.environment.systemPackages ++ h.config.fonts.packages ++ [ h.pkgs.neovim-unwrapped ]) (builtins.attrValues c))"
      ;;
    linux)
      installable="./$1#homeConfigurations.\"jigsaw@garden\""
      apply="h: map ($pick) (h.config.home.packages ++ [ h.pkgs.neovim-unwrapped ])"
      ;;
  esac
  json=$(nix eval --json --no-allow-import-from-derivation "$installable" --apply "$apply") || return 1
  # 版が 1 つも取れなければ失敗
  jq -ce 'map(select(.version != "")) | unique_by(.name) | select(length > 0)' <<<"$json" || {
    echo "版の取れるパッケージが無い: $1" >&2
    return 1
  }
}

backup=$(mktemp)
trap 'rm -f "$backup"' EXIT

rows=""
# flake:表の「場所」
for target in darwin/.config/nix-darwin:Mac linux:garden; do
  flake=${target%:*}
  place=${target#*:}

  old=$(packages "$flake")
  cp "$flake/flake.lock" "$backup"
  nix flake update nixpkgs --flake "./$flake" >&2
  new=$(packages "$flake")

  # 前後の両方にある名前だけを比べる
  changed=$(jq -rn --arg place "$place" --argjson old "$old" --argjson new "$new" '
    ($old | map({key: .name, value: .version}) | from_entries) as $before
    | $new[]
    | select($before[.name] != null and $before[.name] != .version)
    | "| \($place) | \(.name) | \($before[.name]) | \(.version) |"
  ')
  if [ -n "$changed" ]; then
    rows+="$changed"$'\n'
  else
    cp "$backup" "$flake/flake.lock"
  fi
done

if [ -n "$rows" ]; then
  printf '| 場所 | ツール | 今 | 新 |\n|---|---|---|---|\n%s' "$rows"
fi
