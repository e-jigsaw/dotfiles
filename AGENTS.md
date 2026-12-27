# AGENTS.md

このリポジトリで作業するコーディングエージェント向けのガイド。

## Overview

macOS (darwin) の dotfiles を GNU Stow と nix-darwin (Flakes) で管理するリポジトリ。Linux のマシン (garden) は Home Manager で管理する。

- `darwin/`: macOS 固有の設定ファイル (`.zshrc`, `.gitconfig`, nix-darwin フレーク等)
- `common/`: OS 非依存の共通設定 (`dot-gitignore`)
- `files/`: Mac と Linux が共有する設定 (`zsh/aliases.zsh`, `git/aliases`)
- `linux/`: garden (Debian, x86_64) の Home Manager フレークとそのテスト。秘密と SSH の設定は `secrets.nix`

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

Linux (garden) では、同じ `make switch` と `make update` が `linux/` の Home Manager 設定を使う (`jigsaw@garden`)。`make switch` は `linux/flake.lock` で固定した `home-manager` を `nix run` で動かし、既存の dotfile を `*.before-hm` に退避する。`HOST` は使わない。導入の手順は下の「新規マシンセットアップ (garden)」。

`linux/` は `../files`、`../darwin`、`../common` を読むので、git の flake として評価する (`path:` は使わない)。新しいファイルは `git add` してから評価する。

```bash
# linux/ の確認 (Docker が要る。Debian 13 の amd64 コンテナで switch して確認する。約 4 分)
bash linux/test.sh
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

## 新規マシンセットアップ (garden)

garden は Debian 13 (x86_64) で、SSH だけで使う。Home Manager で設定する (flake は `linux/`)。前提: `o/garden` の `setup.sh` が成功していること (curl が入る)。

**最初に開いている SSH 接続 (接続 A) は、手順 3 の確認が終わるまで閉じない。ログアウトも、再接続で置き換えることもしない。Nix のインストールも同じ。** インストーラはシェルの起動ファイルを書き換えるので、壊れた時に、元の接続が残っている必要がある。手順 1 と 2 は接続 A とは別の接続 B で行い、手順 3 の確認では、さらに別の接続を開く。

SSH の接続は、すべて Mac のターミナルから行う (`ssh garden`)。

### 1. Nix のインストール (Determinate Systems)

接続 B (`ssh garden`) で実行する。

```bash
curl --proto '=https' --tlsv1.2 -sSf -L https://install.determinate.systems/nix | sh -s -- install
```

終わったら、接続 B を閉じて、新しい接続 B (`ssh garden`) を開く。それまで `nix` は PATH にない。接続 A は閉じない。

### 2. clone と最初の switch

新しい接続 B で実行する。git と make は Debian に入っていないので、最初の switch だけ `nix shell` で使う。HTTPS で clone する。

```bash
mkdir -p ~/dev/github.com/e-jigsaw
nix shell nixpkgs#git --extra-experimental-features 'nix-command flakes' -c git clone https://github.com/e-jigsaw/dotfiles.git ~/dev/github.com/e-jigsaw/dotfiles
```

clone が成功してから、続けて実行する。

```bash
cd ~/dev/github.com/e-jigsaw/dotfiles && nix shell nixpkgs#git nixpkgs#gnumake --extra-experimental-features 'nix-command flakes' -c make switch
```

既存の `~/.bashrc` などは `*.before-hm` に退避される。git と make は switch で入る。以降は、garden の同じ repo で、入った git と make を使う。

repo の変更を適用する:

```bash
cd ~/dev/github.com/e-jigsaw/dotfiles
git pull && make switch
```

lock を更新する:

```bash
cd ~/dev/github.com/e-jigsaw/dotfiles
make update && make switch
```

`make update` は `linux/flake.lock` を書き換える。次の `git pull` の前に、`git commit -m 'chore: update linux flake.lock' linux/flake.lock` で commit するか、`git restore linux/flake.lock` で元に戻す。commit には、手順 4 の名前とメールアドレスが要る。commit した後は、`git pull` の代わりに `git pull --rebase` を使う (repo にも新しい commit があると、`git pull` は止まる)。元に戻した時は、次の `make switch` で前の lock のバージョンに戻る。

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

### 6. 秘密と SSH

`linux/secrets.nix` が、sops-nix で秘密を復号して `~/.config/sops-nix/secrets/` に置く (0600、実体は `/run/user` の下)。**この repo は公開なので、秘密は暗号化したものも入れない。** 書くのは、名前と置き場所だけ。

次の 2 つは repo の外にある。作り方、送り方、差し替え方は `o/garden` の AGENTS.md の「秘密」。

- `~/.config/sops/garden.yaml`: 暗号化した秘密
- `~/.config/sops/age/keys.txt`: garden の age の鍵

どちらかがない間は、`make switch` は「秘密は置かない」と出して成功する。両方あるのに復号できない時は、他の設定を全部適用した後で、`make switch` が失敗する。前の秘密は残る。

`~/.ssh/config` も Home Manager が管理する。`git.jgs.me` は、ポートと bot の鍵を指定し、repo に書いたホスト鍵だけを信用する。手で足す設定は `~/.ssh/config.local` に書く。

node 24 と bun は、repo に `mise.toml` がない時の既定として Nix で入れる。非対話の SSH でも使える。

### 困った時

bash から zsh への切り替えは、対話の端末で `bash` として起動した時だけ、zsh が 5 秒以内に起動できる時だけ行う。止めるには `NO_ZSH=1`。Mac のターミナルから `ssh -t garden NO_ZSH=1 bash -l` を実行する。`.zshrc` が終了したり止まったりする場合は、この切り替えでは防げない。

前の世代に戻すには、garden で、一覧から戻したい世代の path (`(current)` は含めない) を見て、その `activate` を実行する。

```bash
cd ~/dev/github.com/e-jigsaw/dotfiles
nix run ./linux#home-manager -- generations
<一覧に出た path>/activate
```

`nix run` は、必要なものをダウンロードすることがある。ネットワークが使えない時は、次の一覧でも path (`->` の右側) が分かる。この場所は、Nix の設定によって変わることがある。

```bash
ls -l ~/.local/state/nix/profiles/home-manager-*-link
```

switch は、置き換えるファイルが既にあり、その `.before-hm` もあると、上書きせずに止まる。2 つのファイルを比べて、古い `.before-hm` を別の場所に移してから、もう一度 switch する。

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
