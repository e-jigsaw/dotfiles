#!/usr/bin/env bash
# nixpkgs の input と、版を固定している依存を更新して、版が変わったものを Markdown の表で
# stdout に出す。版が変わらなかった flake は元に戻す。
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

# <ファイル> の <前> の直後に書いてある版を、<リポジトリ> の最新のタグに書き換えて「今 新」を出す。
# 版は 数字.数字.数字 だけを扱う (プレリリースのタグは選ばない)
bump() { # ファイル 前 リポジトリ タグの接頭辞
  local file=$1 before=$2 repo=$3 prefix=$4 current latest
  local number='[0-9]+\.[0-9]+\.[0-9]+'
  current=$(sed -nE "s#^.*$before($number).*\$#\1#p" "$file")
  latest=$(git ls-remote --tags --refs --sort=v:refname "https://github.com/$repo" |
    sed -nE "s#^.*refs/tags/$prefix($number)\$#\1#p" | tail -n 1)
  if [ -z "$current" ] || [ -z "$latest" ]; then
    echo "版が取れない: $repo (今: $current、新: $latest)" >&2
    return 1
  fi
  sed -E "s#($before)$number#\1$latest#" "$file" >"$tmp/bump"
  cat "$tmp/bump" >"$file"
  echo "$current $latest"
}

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

rows=""
# flake:表の「場所」
for target in darwin/.config/nix-darwin:Mac linux:garden; do
  flake=${target%:*}
  place=${target#*:}

  old=$(packages "$flake")
  cp "$flake"/flake.{nix,lock} "$tmp/"
  inputs=(nixpkgs)
  if [ "$place" = Mac ]; then
    # qmd の行は、下の比較で出る (Iris の設定に入っている)
    qmd=$(bump "$flake/flake.nix" 'github:tobi/qmd/v' tobi/qmd v)
    [ "${qmd% *}" = "${qmd#* }" ] || inputs+=(qmd)
  fi
  nix flake update "${inputs[@]}" --flake "./$flake" >&2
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
    cp "$tmp"/flake.{nix,lock} "$flake/"
  fi
done

nix=$(bump linux/test.sh 'NIX_VERSION=' NixOS/nix '')
if [ "${nix% *}" != "${nix#* }" ]; then
  rows+="| linux/test.sh | nix | ${nix% *} | ${nix#* } |"$'\n'
fi

if [ -n "$rows" ]; then
  printf '| 場所 | ツール | 今 | 新 |\n|---|---|---|---|\n%s' "$rows"
fi
