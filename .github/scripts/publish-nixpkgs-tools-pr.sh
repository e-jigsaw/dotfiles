#!/usr/bin/env bash
# update-nixpkgs-tools.sh の表と差分を PR にする。
# 使い方: publish-nixpkgs-tools-pr.sh <表のファイル>
set -euo pipefail

branch=automation/nixpkgs-tools
base=main
title='chore(nix): ツールを更新'
files=(darwin/.config/nix-darwin/flake.{nix,lock} linux/flake.lock linux/test.sh)

table=$(cat "${1:?表のファイルを指定する}")
[ -n "$table" ] || exit 0

cd "$(dirname "$0")/../.."

body="$table

nixpkgs と、版を固定している依存を更新する。取り込む手順は AGENTS.md の「ツールの新版の PR」。"

# --head はブランチ名だけで絞るので、fork からの PR を除く
number=$(gh pr list --head "$branch" --base "$base" --state open --limit 100 \
  --json number,isCrossRepository \
  --jq '[.[] | select(.isCrossRepository | not)][0].number // empty')

if [ -n "$number" ]; then
  current=$(gh pr view "$number" --json body --jq .body)
  current=${current//$'\r'/}
  # 表の後ろの空行まで含めて比べる (行が減っただけの表を同じとみなさない)
  if [[ $current == *"$table"$'\n\n'* ]]; then
    echo "PR #$number は同じ内容" >&2
    exit 0
  fi
fi

export GIT_AUTHOR_NAME='github-actions[bot]'
export GIT_AUTHOR_EMAIL='41898282+github-actions[bot]@users.noreply.github.com'
export GIT_COMMITTER_NAME="$GIT_AUTHOR_NAME"
export GIT_COMMITTER_EMAIL="$GIT_AUTHOR_EMAIL"

git switch -C "$branch"
git commit -m "$title" -- "${files[@]}"
git push --force origin "HEAD:refs/heads/$branch"

if [ -z "$number" ]; then
  gh pr create --head "$branch" --base "$base" --title "$title" --body "$body"
else
  # 本文の更新と push だけでは通知が来ないので、コメントも付ける。
  # 本文を先に変えると、コメントに失敗した時に次の実行で「同じ内容」になり、通知が来ない
  gh pr comment "$number" --body "内容が変わった。

$table"
  gh pr edit "$number" --body "$body"
fi
