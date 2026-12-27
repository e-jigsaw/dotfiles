# AGENTS.md

このリポジトリで作業するコーディングエージェント向けのガイド。

## Overview

macOS (darwin) の dotfiles を GNU Stow と nix-darwin (Flakes) で管理するリポジトリ。Linux のマシン (garden) の設定は別の repo (Forgejo の `o/garden`) にある。

- `darwin/`: macOS 固有の設定ファイル (`.zshrc`, `.gitconfig`, nix-darwin フレーク等)
- `common/`: OS 非依存の共通設定 (`dot-gitignore`)
- `files/`: Mac と Linux が共有する設定 (`zsh/aliases.zsh`, `git/aliases`)

次のファイルは、`o/garden` の Home Manager の設定が、この repo の main を flake の input として読む。**消したり場所を変えたりする時は、`o/garden` も直す。** 版は向こうの `flake.lock` で固定しているので、変更が garden に入るのは、向こうで input を更新した時。

- `files/zsh/aliases.zsh`、`files/git/aliases`、`common/dot-gitignore`
- `darwin/.config/starship.toml` (`user_bg = ` で始まる行を置き換えて使う)
- `darwin/.config/nix-darwin/nvim/`

## 設定の適用

```bash
# darwin 設定を適用 (GNU Stow)
stow -v -t ~ darwin

# common 設定を適用
stow -v -t --dotfiles ~ common

# nix-darwin 設定を適用 (リポジトリ直下で)
make switch

# nix flake inputs の更新 (リポジトリ直下で)
make update

# Nix ガベージコレクション
nix-collect-garbage -d
```

nix-darwin の switch は `darwin-rebuild switch` を直接叩かず `make switch` を使う。`LocalHostName` から flake の構成名 (`darwinConfigurations.<host>`) を選んで `sudo darwin-rebuild switch --flake ~/.config/nix-darwin#<host>` を実行してくれる。ホストを明示したい時は `make switch HOST=<name>`。sudo のパスワードが要るので、エージェントからは実行できない。ユーザに `! make switch` を打ってもらう。

## 新規マシンセットアップ (Mac)

新しい Mac を一から設定する手順。

### 1. Xcode Command Line Tools

```bash
xcode-select --install
```

### 2. dotfiles リポジトリの clone

```bash
mkdir -p ~/dev/github.com/e-jigsaw
cd ~/dev/github.com/e-jigsaw
git clone git@github.com:e-jigsaw/dotfiles.git
```

### 3. Nix のインストール (Determinate Systems)

```bash
curl --proto '=https' --tlsv1.2 -sSf -L https://install.determinate.systems/nix | sh -s -- install
```

インストール完了後、ターミナルを再起動。

### 4. GNU Stow で dotfiles を適用

```bash
cd ~/dev/github.com/e-jigsaw/dotfiles

# nix-darwin の設定ファイルを先に配置する
stow -v -t ~ darwin

# Iris のみで必要な設定
stow -v -t ~ darwin-iris

# common 設定
stow -v --dotfiles -t ~ common
```

### 5. nix-darwin のセットアップ

```bash
cd ~/.config/nix-darwin
nix run nix-darwin -- switch --flake .
```

これにより以下がまとめて適用される:
- `environment.systemPackages` に列挙した CLI ツール群
- Homebrew Casks (ghostty, VSCode 等)
- macOS システム設定 (Dock, Finder, KeyRepeat)
- Nerd Fonts

### 6. mise でランタイムをインストール

```bash
# Node.js
mise install node@latest

# 必要に応じて
mise install deno@latest
```

### 7. GPG の設定

新しいマシンでは新規に GPG 鍵を生成して使う。

```bash
# 鍵を生成
gpg --gen-key

# 生成した鍵の ID を確認
gpg --list-secret-keys --keyid-format LONG

# pinentry-mac を設定
echo "pinentry-program $(which pinentry-mac)" >> ~/.gnupg/gpg-agent.conf
gpgconf --kill gpg-agent
```

生成した鍵 ID とマシンごとの email を `~/.gitconfig.local` に書く:

```bash
cat > ~/.gitconfig.local << 'EOF'
[user]
    email = <このマシンで使うメールアドレス>
    signingkey = <鍵ID>
EOF
```

GitHub にも公開鍵を登録する:

```bash
gpg --armor --export <鍵ID>  # 出力を GitHub の GPG Keys に登録
```

### 8. SSH 鍵の設定

GitHub 等に登録している SSH 鍵をバックアップから復元するか、新規生成して登録する。

```bash
# 新規生成する場合
ssh-keygen -t ed25519 -C "m@jgs.me"
cat ~/.ssh/id_ed25519.pub  # GitHub に登録
```

### 完了確認

```bash
which starship   # starship が使える
mise list        # ランタイム確認
gpg --list-secret-keys  # GPG 鍵確認
```

## Architecture

### GNU Stow によるシンボリックリンク管理

`darwin/` 以下のファイルが `~` にシンボリックリンクされる。`common/` は `--dotfiles` オプションで `dot-` プレフィックスを `.` に変換して配置。

### nix-darwin フレーク

`darwin/.config/nix-darwin/` に配置。Determinate Systems インストーラーで Nix デーモンを管理するため `nix.enable = false`。Homebrew 統合あり (`homebrew.enable = true`)。対象ホスト: `JigsawStudio` (aarch64-darwin)。

パッケージは Nix (`configuration.nix` の `environment.systemPackages`) と Homebrew Casks の両方で管理している。

codex は `modules/common.nix` で入れる。mise の node に `npm i -g @openai/codex` で入れると、mise の shim が Nix 版より PATH で先に来て隠してしまうので、npm では入れない。

`JigsawMini` は セルフホストの Forgejo の Actions runner を常駐させている (`modules/forgejo-runner.nix`)。専用ユーザ `forgejo-runner` の launchd daemon で、label は `mini`。job は container 無しで mini の上で直接走る。

Forgejo への接続情報 (URL、UUID、token) は repo に置かず、mini の `/var/lib/forgejo-runner/connection.yaml` に手で書く。daemon は起動時に `/etc/forgejo-runner/config.yaml` とこのファイルを繋げて設定にする。ファイルが無い間は起動せず待つ。

Forgejo の Settings → Actions → Runners で runner を作ると UUID と token が出るので、mini で次を実行する。`forgejo-runner register` は deprecated で使わない。

```bash
sudo -u forgejo-runner tee /var/lib/forgejo-runner/connection.yaml >/dev/null <<'YAML'
server:
  connections:
    forgejo:
      url: <Forgejo の URL>
      uuid: <UUID>
      token: <token>
YAML
sudo chmod 600 /var/lib/forgejo-runner/connection.yaml
sudo launchctl kickstart -k system/org.nixos.forgejo-runner
```

label は `/etc/forgejo-runner/config.yaml` の `runner.labels` が使われる。ログは `/var/lib/forgejo-runner/runner.log`。

### 共有の alias

`files/zsh/aliases.zsh` と `files/git/aliases` は Mac と Linux で共有する。`darwin/.zshrc` は自分のシンボリックリンクをたどって `aliases.zsh` を読む。`darwin/.gitconfig` は `~/.gitconfig.aliases` を include する。`darwin/.gitconfig.aliases` は `../files/git/aliases` への相対リンクなので、Mac では repo の配置先を問わない。既存の Mac でも変更を取り込んだら一度 `stow -v -t ~ darwin` を実行する。

### バージョン管理

Git を使用。`.gitconfig` で GPG 署名が強制されている (`commit.gpgsign = true`)。`init.defaultBranch` は `m` だが、このリポジトリのデフォルトブランチは `main`。

## スタック

- **Shell:** zsh (補完は carapace + fzf-tab)
- **プロンプト:** Starship
- **ツールバージョン管理:** mise
- **パッケージ管理:** Nix (nix-darwin) + Homebrew
- **VCS:** git
- **ランタイム:** Node.js (pnpm/bun), Go, Deno

## 設定スタイル

- zsh エイリアスは短く直感的に (`g` → git, `d` → deno, `p` → pnpm, `b` → bun)
- 設定ファイルはセクションごとにコメントで区切る

## ドキュメント

手順や運用に必要なことは、この AGENTS.md に書く。設計、計画、過去の記録やメモは、rill の project `dotfiles` に置く。`docs/` は使わない。
