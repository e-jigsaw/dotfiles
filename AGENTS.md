# AGENTS.md

このリポジトリで作業するコーディングエージェント向けのガイド。

## Overview

macOS (darwin) の dotfiles を GNU Stow と nix-darwin (Flakes) で管理するリポジトリ。Linux のマシン (garden) は Home Manager で管理する。garden の設定のうち、公開しないものは Forgejo の `o/garden` にある。

- `darwin/`: macOS 固有の設定ファイル (`.zshrc`, `.gitconfig`, nix-darwin フレーク等)
- `common/`: OS 非依存の共通設定 (`dot-gitignore`)
- `files/`: Mac と Linux が共有する設定 (`zsh/aliases.zsh`, `git/aliases`)
- `linux/`: garden (Debian, x86_64) の Home Manager フレークとそのテスト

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

Linux (garden) では、同じ `make switch` と `make update` が `linux/` の Home Manager 設定を使う (`jigsaw@garden`)。`make switch` は `linux/flake.lock` で固定した `home-manager` を `nix run` で動かし、既存の dotfile を `*.before-hm` に退避する。`HOST` は使わない。

**garden には、ここの `make switch` ではなく、Mac の `o/garden` の `./deploy.sh` で適用する。** `o/garden` は、この repo の `linux/` の flake を input として読み、公開しない設定 (秘密の配置、Forgejo への SSH) を重ねる。ここの `make switch` だとその分が外れるので、`deploy.sh` で適用したことがある garden では止まる。外してよければ `make switch PUBLIC_ONLY=1`。

`o/garden` は、この repo の版を自分の `flake.lock` で固定している。ここの変更を garden に入れるには、main に merge してから、向こうで lock を更新して適用する。`homeConfigurations."jigsaw@garden"` と `packages.x86_64-linux.home-manager` は向こうが使うので、名前を変える時は向こうも直す。導入の手順は下の「新規マシンセットアップ (garden)」。

`linux/` は `../files`、`../darwin`、`../common` を読むので、git の flake として評価する (`path:` は使わない)。新しいファイルは `git add` してから評価する。

```bash
# linux/ の確認 (Docker が要る。Debian 13 の amd64 コンテナで switch して確認する。約 4 分)
bash linux/test.sh
```

## 固定した版の更新 (Renovate)

Mend の Renovate GitHub App が、版を固定している依存の新しい版を見つけて PR を出す。設定は `renovate.json`。

対象は `darwin/.config/nix-darwin/flake.nix` の qmd と、`linux/test.sh` の `NIX_VERSION`。ブランチ追従の input は対象外で、`make update` で上げる。版を固定する依存を足したら、`renovate.json` の `customManagers` にも足す。

qmd の PR は `flake.nix` しか変えない。merge の前に、PR のブランチで `flake.lock` を更新して push する。push すると Renovate はその PR を更新しなくなるので、取り込む時に行う。

```bash
gh pr checkout <番号>
nix flake update qmd --flake ./darwin/.config/nix-darwin
git commit -am 'chore(nix): update flake.lock for qmd'
git push
```

merge したら、Iris で `make switch` する (qmd は Iris だけに入る)。

`NIX_VERSION` の PR は lock の更新が要らない。merge の前に、PR のブランチで `bash linux/test.sh` を流す。

`renovate.json` を変えたら、リポジトリ直下で次を実行して確かめる。ファイル名を渡すと self-host 用の設定として検証されるので、渡さない。

```bash
npx -y --package renovate -- renovate-config-validator --strict
```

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
- Homebrew Casks (1password-cli 等)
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

## 新規マシンセットアップ (garden)

garden は Debian 13 (x86_64) で、SSH だけで使う。Home Manager で設定する (flake は `linux/`)。前提: `o/garden` の `setup.sh` が成功していること (curl が入る)。

**最初に開いている SSH 接続 (接続 A) は、手順 3 の確認が終わるまで閉じない。ログアウトも、再接続で置き換えることもしない。Nix のインストールも同じ。** インストーラはシェルの起動ファイルを書き換えるので、壊れた時に、元の接続が残っている必要がある。手順 1 は接続 A とは別の接続 B で行い、手順 3 の確認では、さらに別の接続を開く。

SSH の接続は、すべて Mac のターミナルから行う (`ssh garden`)。

### 1. Nix のインストール (Determinate Systems)

接続 B (`ssh garden`) で実行する。

```bash
curl --proto '=https' --tlsv1.2 -sSf -L https://install.determinate.systems/nix | sh -s -- install
```

終わったら、接続 B を閉じる。接続 A は閉じない。

### 2. 最初の適用

Mac の `o/garden` で実行する。garden に repo を clone する必要はない。

```bash
./deploy.sh --no-secrets
```

既存の `~/.bashrc` などは `*.before-hm` に退避される。その後の更新と、秘密の置き方は、`o/garden` の AGENTS.md にある。

`linux/` の input (nixpkgs など) の版を上げる時は、Linux なら `make update`、Mac なら `nix flake update --flake ./linux` を実行し、`linux/flake.lock` を commit する。

### 3. 新しいログインの確認

Mac の新しいターミナルで、新しい接続を開く。

```bash
ssh garden
```

その接続で次を実行し、zsh のバージョンが出ることを確認する。空なら zsh ではないので、失敗。プロンプトだけでは、zsh かどうか分からない。

```bash
echo "$ZSH_VERSION"
```

さらに別の Mac のターミナルで、非対話の SSH でコマンドが使えることを確認する。

```bash
ssh garden 'command -v rg claude'
```

zsh のバージョンが出て、2 つとも `~/.nix-profile/bin/` の path が出たら、接続 A を閉じてよい。どちらかが失敗したら、接続 A を閉じずに、下の「困った時」を見る。

### 4. ~/.gitconfig.local

garden で実行する。名前、メールアドレス、認証の設定は repo に入れず、ここに書く。ファイルが既にある時は、`cat >` で上書きせずに、エディタで編集する。

```bash
cat > ~/.gitconfig.local << 'EOF'
[user]
    name = <名前>
    email = <メールアドレス>
EOF
```

### 5. Claude Code のログイン

garden で実行する。

```bash
claude auth login
```

### 困った時

bash から zsh への切り替えは、対話の端末で `bash` として起動した時だけ、zsh が 5 秒以内に起動できる時だけ行う。止めるには `NO_ZSH=1`。Mac のターミナルから `ssh -t garden NO_ZSH=1 bash -l` を実行する。`.zshrc` が終了したり止まったりする場合は、この切り替えでは防げない。

前の世代に戻すには、garden で、一覧から戻したい世代の path (`(current)` は含めない) を見て、その `activate` を実行する。

```bash
nix run "path:$HOME/.local/share/garden/home#home-manager" -- generations
<一覧に出た path>/activate
```

`nix run` は、必要なものをダウンロードすることがある。ネットワークが使えない時は、次の一覧でも path (`->` の右側) が分かる。この場所は、Nix の設定によって変わることがある。

```bash
ls -l ~/.local/state/nix/profiles/home-manager-*-link
```

switch は、置き換えるファイルが既にあり、その `.before-hm` もあると、上書きせずに止まる。2 つのファイルを比べて、古い `.before-hm` を別の場所に移してから、もう一度適用する。

最初の switch の前に戻すには、`*.before-hm` を元の名前に戻す。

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

- **Shell:** zsh (補完は carapace + fzf-tab)。Linux は Oh My Zsh を使う
- **プロンプト:** Starship
- **ツールバージョン管理:** mise
- **パッケージ管理:** Nix (nix-darwin / Home Manager) + Homebrew
- **VCS:** git
- **ランタイム:** Node.js (pnpm/bun), Go, Deno

## 設定スタイル

- zsh エイリアスは短く直感的に (`g` → git, `d` → deno, `p` → pnpm, `b` → bun)
- 設定ファイルはセクションごとにコメントで区切る

## ドキュメント

手順や運用に必要なことは、この AGENTS.md に書く。設計、計画、過去の記録やメモは、rill の project `dotfiles` に置く。`docs/` は使わない。
