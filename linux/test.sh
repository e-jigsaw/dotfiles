#!/bin/bash
# garden の Home Manager 設定を、Debian 13 (linux/amd64) のコンテナで確認する
#
#   bash linux/test.sh
#
# 引数 (root / switch / check) は、このスクリプトがコンテナの中で自分を呼ぶ時に使う
set -euo pipefail

readonly NIX_VERSION=2.36.0
readonly MARK='# garden-hm-test: 元の .bashrc'
readonly BASE_PATH=/usr/local/bin:/usr/bin:/bin
# ログインシェルでは、Debian の /etc/profile が PATH をこの値にする
readonly LOGIN_PATH=/usr/local/bin:/usr/bin:/bin:/usr/local/games:/usr/games
readonly NIX_PATHS=/home/jigsaw/.nix-profile/bin:/nix/var/nix/profiles/default/bin
readonly LOCAL_BIN=/home/jigsaw/.local/bin
readonly MISE_SHIMS=/home/jigsaw/.local/share/mise/shims
readonly SECRET=/home/jigsaw/.config/sops-nix/secrets/forgejo_ssh_key

# ---- コンテナ: root での準備 ----

setup_root() {
  export DEBIAN_FRONTEND=noninteractive
  apt-get update
  # git は Nix で入るものを使うので、ここでは入れない
  apt-get install -y --no-install-recommends ca-certificates curl expect openssh-client xz-utils
  useradd -m -s /bin/bash jigsaw
  install -d -o jigsaw -g jigsaw /nix
  mkdir -p /etc/nix
  # エミュレーション環境では sandbox と seccomp が動かない。
  # flakes は有効にしない (Makefile が有効にすることを確認する)
  cat >/etc/nix/nix.conf <<'EOF'
sandbox = false
filter-syscalls = false
EOF
}

# ---- コンテナ: Nix のインストールと switch ----

setup_switch() {
  if [ ! -e ~/.nix-profile/bin/nix ]; then
    curl -fsSL "https://releases.nixos.org/nix/nix-$NIX_VERSION/install" -o /tmp/install-nix
    sh /tmp/install-nix --no-daemon --yes --no-channel-add --no-modify-profile
    echo "$MARK" >~/.bashrc
  fi
  PATH="$HOME/.nix-profile/bin:$PATH"
  # AGENTS.md の最初の switch と同じ。git と make は Nix で一時的に使う
  nix shell nixpkgs#git nixpkgs#gnumake --extra-experimental-features 'nix-command flakes' \
    -c make switch
}

# ---- コンテナ: 確認 ----

failed=0

# is <名前> <実際の値> <期待する値>
is() {
  if [ "$2" = "$3" ]; then
    echo "ok   $1"
  else
    echo "FAIL $1"
    echo "       期待: $(printf '%q' "$3")"
    echo "       実際: $(printf '%q' "$2")"
    failed=1
  fi
}

# PATH にも環境変数にも Nix がない、ログイン直後と同じ状態で実行する
clean() {
  env -i HOME="$HOME" USER=jigsaw LOGNAME=jigsaw SHELL=/bin/bash TERM=xterm-256color \
    LANG=C.UTF-8 PATH="$BASE_PATH" timeout --foreground -k 5 120 "$@" </dev/null
}

# in_pty <入力> <コマンド...>
# pty でシェルを起動し、その実体を "comm|引数" で出力する。<入力> が空でなければ、
# それを入力した後の実体も出力する。止まったり先に終わったりしたら、その旨を出力する。
# <入力> が - なら何も入力せず、コマンドが自分で出力する <...> を読む。
# -c で確認すると zsh に切り替わらないのが正しい動作になるので、必ず入力で渡す
in_pty() {
  clean expect -f "$work/pty.exp" "$@" || true
}

write_pty_script() {
  cat >"$work/pty.exp" <<'EOF'
log_user 0
set timeout 60
set input [lindex $argv 0]
set result {}

proc finish {message} {
  global result
  lappend result $message
  puts [join $result " / "]
  exit
}

# 入力のエコーには <%s|%s> と出るので、結果の行とは区別できる
proc probe {} {
  send -- {printf '<%s|%s>\n' "$(cat /proc/$$/comm)" "$(tr '\0' ' ' </proc/$$/cmdline)"}
  send -- "\r"
  read_result
}

proc read_result {} {
  global result
  expect {
    -re {<([a-z]+\|[^>]*[^> ]) *>} { lappend result $expect_out(1,string) }
    timeout { finish timeout }
    eof { finish eof }
  }
}

spawn -noecho {*}[lrange $argv 1 end]
if {$input eq "-"} {
  read_result
} else {
  probe
  if {$input ne ""} {
    send -- "$input\r"
    probe
  }
  send -- "exit\r"
}
expect {
  eof {}
  timeout { finish "exit timeout" }
}
finish done
EOF
}

check_backup() {
  is 'バックアップ' "$(cat ~/.bashrc.before-hm)" "$MARK"
}

check_make() {
  is 'make (前提: Debian にない)' "$(clean bash -c 'type -P make')" ''
  is 'make (前提: flakes が無効)' \
    "$(cat /etc/nix/nix.conf ~/.config/nix/nix.conf 2>/dev/null | grep -c experimental)" 0
  is 'make は switch で入る' \
    "$(clean bash -c '. ~/.bashrc; command -v make')" "$HOME/.nix-profile/bin/make"
  is 'make -n update: コマンド' \
    "$(clean bash -c '. ~/.bashrc; make -n update' | grep -c 'nix flake update --flake')" 1
  is 'make -n update: linux の flake' \
    "$(clean bash -c '. ~/.bashrc; make -n update' | grep -c "$PWD/linux")" 1
  # 2 回目以降の switch は、入った make で行う
  is '2 回目の make switch' \
    "$(clean bash -c '. ~/.bashrc; cd ~/dotfiles && make switch >/dev/null 2>&1 && echo ok')" ok
}

check_noninteractive() {
  is '非対話の PATH (前提: 継承した PATH にはない)' \
    "$(clean bash -c 'type -P rg claude')" ''
  is '非対話の PATH' \
    "$(clean bash -c '. ~/.bashrc; command -v rg claude')" \
    "$(printf "$HOME/.nix-profile/bin/%s\n" rg claude)"
  is '非対話の PATH は重複しない' \
    "$(clean bash -c '. ~/.bashrc; . ~/.bashrc; echo "$PATH"')" "$LOCAL_BIN:$NIX_PATHS:$BASE_PATH"
  # 全体を比べて、重複も、足りないものも見つける
  is '対話の PATH は重複しない' \
    "$(clean bash -ic 'echo "$PATH"' 2>/dev/null)" "$LOCAL_BIN:$NIX_PATHS:$BASE_PATH"
  is '対話の PATH は重複しない (ログインシェル)' \
    "$(clean bash -lic 'echo "$PATH"' 2>/dev/null)" "$LOCAL_BIN:$NIX_PATHS:$LOGIN_PATH"
  is '非対話の出力' "$(clean bash -c '. ~/.bashrc' 2>&1)" ''
  is '非対話の終了コード (&&)' \
    "$(clean bash -c '. ~/.bashrc && echo reached' 2>&1; echo "exit=$?")" $'reached\nexit=0'
  is '非対話の終了コード (set -e)' \
    "$(clean bash -ec '. ~/.bashrc; echo reached' 2>&1; echo "exit=$?")" $'reached\nexit=0'
}

# 未定義の変数を参照すると、後のコマンドが何も出さずに実行されなくなる
check_nounset() {
  is '非対話の終了コード (set -eu)' \
    "$(clean bash -euc '. ~/.bashrc; echo reached' 2>&1; echo "exit=$?")" $'reached\nexit=0'
  # bash は、起動した時に TERM がなければ dumb にするので、中で消す
  is '非対話の終了コード (set -eu、TERM なし)' \
    "$(clean bash -euc 'unset TERM; . ~/.bashrc; echo reached' 2>&1; echo "exit=$?")" \
    $'reached\nexit=0'
  is 'ログインシェル (set -u)' \
    "$(clean bash -luc 'command -v rg' 2>&1)" "$HOME/.nix-profile/bin/rg"
  is 'ログインシェル (set -u、TERM なし)' \
    "$(clean env -u TERM bash -luc 'command -v rg' 2>&1)" "$HOME/.nix-profile/bin/rg"
}

check_path_order() {
  local rex="$work/rex" proj="$work/proj"
  install -D -m 755 /dev/null "$LOCAL_BIN/rex"
  install -D -m 755 /dev/null "$rex/rex"
  install -D -m 755 /dev/null "$proj/gh"
  # 先頭以外に REX_BIN_DIR がある PATH と、.bashrc を読んだ後の PATH
  local path="$proj:$NIX_PATHS:$rex:$LOCAL_BIN:$BASE_PATH"
  local ordered="$proj:$NIX_PATHS:$LOCAL_BIN:$BASE_PATH"

  is '~/.local/bin (bash -lc)' "$(clean bash -lc 'command -v rex')" "$LOCAL_BIN/rex"
  is 'REX_BIN_DIR を優先 (bash -lc)' \
    "$(clean env REX_BIN_DIR="$rex" bash -lc 'command -v rex')" "$rex/rex"
  is '空の REX_BIN_DIR は足さない' \
    "$(clean env REX_BIN_DIR= bash -c '. ~/.bashrc; echo "$PATH"')" \
    "$LOCAL_BIN:$NIX_PATHS:$BASE_PATH"
  is 'PATH の順番' \
    "$(clean env REX_BIN_DIR="$rex" PATH="$path" bash -c '. ~/.bashrc; echo "$PATH"')" \
    "$rex:$ordered"

  # zsh でも同じ順番になる。違いは、REX_BIN_DIR の次に入る mise のディレクトリだけ。
  # 切り替わるように入力で渡し、mise がプロンプトと cd で PATH を変えた後に確認する
  is 'zsh の PATH (前提: ログインで切り替わる)' \
    "$(in_pty "cd /; print -r -- \$PATH >$work/path-login" env REX_BIN_DIR="$rex" bash -l)" \
    'zsh|zsh -l / zsh|zsh -l / done'
  is 'zsh の PATH (ログインシェル)' \
    "$(cat "$work/path-login")" "$rex:$MISE_SHIMS:$LOCAL_BIN:$NIX_PATHS:$LOGIN_PATH"
  is 'zsh の PATH (前提: 切り替わる)' \
    "$(in_pty "cd /; print -r -- \$PATH >$work/path" env REX_BIN_DIR="$rex" PATH="$path" bash)" \
    'zsh|zsh / zsh|zsh / done'
  is 'zsh の PATH の順番' "$(cat "$work/path")" "$rex:$MISE_SHIMS:$ordered"

  # Nix より前にあるプロジェクトのコマンドを、そのまま優先する
  is 'PATH の先頭のコマンドを優先' \
    "$(clean env PATH="$proj:$NIX_PATHS:$BASE_PATH" bash -c '. ~/.bashrc; command -v gh')" \
    "$proj/gh"
  is 'PATH の先頭のコマンドを優先 (bash -ic)' \
    "$(clean env PATH="$proj:$NIX_PATHS:$BASE_PATH" bash -ic 'command -v gh' 2>/dev/null)" \
    "$proj/gh"
  is '変数と関数を残さない (bash -ic)' \
    "$(clean bash -ic 'compgen -v __hm_; compgen -A function __hm_; echo end' 2>/dev/null)" end
}

check_interactive() {
  is '対話' "$(in_pty '' bash -l)" 'zsh|zsh -l / done'
  is '対話 (SSH のログインと同じ -bash)' \
    "$(in_pty '' bash -c 'exec -a -bash bash')" 'zsh|zsh -l / done'
  is '対話 (/bin/bash -l)' "$(in_pty '' /bin/bash -l)" 'zsh|zsh -l / done'
  is '対話 (ログインシェルではない)' "$(in_pty '' bash)" 'zsh|zsh / done'
  is '対話 (bash --login -i)' "$(in_pty '' bash --login -i)" 'zsh|zsh -l / done'
  is 'NO_ZSH=1' "$(in_pty '' env NO_ZSH=1 bash -l)" 'bash|bash -l / done'
  # 続けて exit しておくと、最後の exit 1 回で両方のシェルが終わる
  is '入れ子の bash' "$(in_pty 'bash; exit' bash -l)" 'zsh|zsh -l / bash|bash / done'
  is 'bash -ic の出力' "$(clean bash -ic 'echo ok' 2>/dev/null)" ok
  # 最後のコマンドは exec されて実体が変わるので、true を足す
  is 'bash -ic の実体' "$(clean bash -ic 'cat /proc/$$/comm; true' 2>/dev/null)" bash
}

# 対話モードでも、スクリプトや pipe の時は bash のまま実行する
check_interactive_script() {
  local script="$work/script.sh"
  cat >"$script" <<'EOF'
printf '<%s|%s>\n' "$(cat /proc/$$/comm)" "$#:$1:$2"
EOF
  is 'bash -i スクリプト' "$(in_pty - bash -i "$script")" 'bash|0:: / done'
  is 'bash -i スクリプト (引数あり)' \
    "$(in_pty - bash -i "$script" 'a b' c)" 'bash|2:a b:c / done'
  # 引数がなく、$0 も普通の起動と同じになるスクリプト
  install -D "$script" "$work/named/bash"
  is 'bash -i スクリプト (名前が bash)' \
    "$(in_pty - env -C "$work/named" bash -i bash)" 'bash|0:: / done'
  # 途中で .bashrc を読む rcfile を、最後まで実行する
  cat >"$work/rcfile" <<'EOF'
. ~/.bashrc
printf '<%s|%s>\n' "$(cat /proc/$$/comm)" RC-CONTINUED
exit
EOF
  is 'bash --rcfile' "$(in_pty - bash --rcfile "$work/rcfile")" 'bash|RC-CONTINUED / done'
  is 'bash -s (引数あり)' "$(in_pty '' bash -s a)" 'bash|bash -s a / done'

  is 'bash -i に pipe' \
    "$(clean bash -c 'echo "cat /proc/\$\$/comm; true" | bash -i' 2>/dev/null)" bash
  # stdin と stdout の条件を、片方ずつ確認する
  is 'bash -i に pipe (stdout は端末)' \
    "$(in_pty - bash -c 'cat "$0" | bash -i' "$script")" 'bash|0:: / done'
  is 'bash -i から pipe (stdin は端末)' \
    "$(in_pty '' bash -c 'bash -i | cat')" 'bash|bash -i / done'
}

# check_broken_zsh <名前> <zsh の代わりに実行するコマンド>
check_broken_zsh() {
  local bin
  bin=$(mktemp -d)
  printf '#!/bin/sh\necho called >%s/called\n%s\n' "$bin" "$2" >"$bin/zsh"
  chmod +x "$bin/zsh"
  # 入れ子のシェルと同じ環境にする。ログインシェルでは /etc/profile が PATH を作り直す
  is "$1" \
    "$(in_pty '' env __HM_SESS_VARS_SOURCED=1 PATH="$bin:$NIX_PATHS:$BASE_PATH" bash)" \
    'bash|bash / done'
  is "$1 (前提: 優先された)" "$(cat "$bin/called")" called
}

check_zsh_aliases() {
  # @l は、global alias を正しく調べられていることの確認
  is 'zsh の alias' \
    "$(clean bash -c '. ~/.bashrc; exec zsh -ic "$0"' \
      'print -r -- "$aliases[gs], $aliases[ga], @l=$+galiases[@l], @c=$+galiases[@c]$+aliases[@c]"' \
      2>/dev/null)" \
    'git st, git add, @l=1, @c=00'
}

check_git() {
  local repo="$work/repo"
  is 'git (前提: ~/.gitconfig.local がない)' "$(ls -d ~/.gitconfig.local 2>/dev/null)" ''
  is 'git st' \
    "$(clean bash -c '. ~/.bashrc; git init -q "$0" && cd "$0" && git st' "$repo" 2>&1)" \
    '## No commits yet on m'
  is 'commit.gpgsign' "$(clean bash -c '. ~/.bashrc; git config commit.gpgsign')" false
  is 'core.excludesfile' \
    "$(clean bash -c '. ~/.bashrc; cat "$(git config --type=path core.excludesfile)"')" \
    "$(cat common/dot-gitignore)"
}

check_starship() {
  local src=darwin/.config/starship.toml dst=~/.config/starship.toml
  is 'starship の user_bg' "$(grep '^user_bg = ' "$dst")" 'user_bg = "#79740e"'
  is 'starship の host_bg' "$(grep '^host_bg = ' "$dst")" "$(grep '^host_bg = ' "$src")"
  is 'starship の user_bg 以外' "$(grep -v '^user_bg = ' "$dst")" "$(grep -v '^user_bg = ' "$src")"
}

check_nvim() {
  is 'Neovim' \
    "$(clean bash -c '. ~/.bashrc; nvim --headless +qa >/dev/null 2>&1 && echo ok')" ok
  # 設定のエラーでは終了コードが変わらないので、出力も確認する。
  # 初回だけ、neo-tree がログのディレクトリがないと警告するので、2 回目で見る
  is 'Neovim の出力' "$(clean bash -c '. ~/.bashrc; nvim --headless +qa' 2>&1)" ''
}

check_runtimes() {
  is '非対話の node と bun' "$(clean bash -c '. ~/.bashrc; command -v node bun')" \
    "$(printf "$HOME/.nix-profile/bin/%s\n" node bun)"
  is 'node のバージョン' "$(clean bash -c '. ~/.bashrc; node -p "process.versions.node.split(\".\")[0]"')" 24
}

check_ssh() {
  local conf hosts
  conf=$(clean ssh -G git.jgs.me 2>&1)
  hosts=$(sed -n 's/^globalknownhostsfile //p' <<<"$conf")
  is 'ssh: 接続先' "$(grep -E '^(user|port|identitiesonly|stricthostkeychecking) ' <<<"$conf" | sort)" \
    $'identitiesonly yes\nport 2222\nstricthostkeychecking true\nuser git'
  is 'ssh: 鍵' "$(sed -n 's/^identityfile //p' <<<"$conf")" "$SECRET"
  is 'ssh: ホスト鍵' "$(ssh-keygen -F '[git.jgs.me]:2222' -f "$hosts" 2>&1 | grep -c ' ssh-ed25519 ')" 1
  is 'ssh: 他のホストには使わない' "$(clean ssh -G example.com 2>/dev/null | grep -cE '^port 2222|sops-nix')" 0
}

# コンテナでは systemd の user manager が動かないので、unit のコマンドを直接実行する
check_secrets() {
  local dir=~/.config/sops unit=~/.config/systemd/user/sops-nix.service
  is '秘密がない (前提)' "$(ls -d "$dir" "$SECRET" 2>/dev/null)" ''
  is '秘密がない: unit は動かない' "$(sed -n 's/^ConditionPathExists=//p' "$unit" | sort)" \
    "$dir/age/keys.txt"$'\n'"$dir/garden.yaml"
  is '秘密がない: make switch' \
    "$(clean bash -c '. ~/.bashrc; cd ~/dotfiles && make switch 2>&1 | grep -c "秘密は置かない"')" 1

  # 使い捨ての鍵で、AGENTS.md と同じ形のファイルを作る
  install -d -m 700 "$dir" "$dir/age"
  clean bash -c '. ~/.bashrc; age-keygen -o ~/.config/sops/age/keys.txt' 2>/dev/null
  ssh-keygen -q -t ed25519 -N '' -C test -f "$work/bot"
  { echo 'forgejo_ssh_key: |'; sed 's/^/  /' "$work/bot"; } >"$work/garden.yaml"
  PATH="$NIX_PATHS:$BASE_PATH" nix --extra-experimental-features 'nix-command flakes' \
    shell --inputs-from ./linux nixpkgs#sops -c sops encrypt \
    --age "$("$HOME/.nix-profile/bin/age-keygen" -y "$dir/age/keys.txt")" "$work/garden.yaml" \
    >"$dir/garden.yaml" 2>"$work/sops.log" || cat "$work/sops.log"
  is '秘密 (前提: 暗号化されている)' "$(grep -c '^forgejo_ssh_key: ENC\[' "$dir/garden.yaml")" 1

  local run
  run=$(sed -n 's/^ExecStart=//p' "$unit")
  mkdir -m 700 "$work/runtime"
  is '秘密を置く' "$(clean env XDG_RUNTIME_DIR="$work/runtime" "$run" >/dev/null 2>"$work/err"; echo "exit=$?")" exit=0
  is '秘密の中身' "$(cmp "$SECRET" "$work/bot" 2>&1 && echo same)" same
  is '秘密の権限' "$(stat -Lc %a "$SECRET")" 600
  is '秘密を ssh が読める' "$(ssh-keygen -y -f "$SECRET" | cut -d' ' -f1,2)" "$(cut -d' ' -f1,2 "$work/bot.pub")"

  # 復号できない鍵では失敗し、前の秘密を残す
  rm "$dir/age/keys.txt"
  clean bash -c '. ~/.bashrc; age-keygen -o ~/.config/sops/age/keys.txt' 2>/dev/null
  is '違う鍵: 失敗する' \
    "$(clean env XDG_RUNTIME_DIR="$work/runtime" "$run" >/dev/null 2>&1 && echo ok || echo failed)" failed
  is '違う鍵: 前の秘密を残す' "$(cmp "$SECRET" "$work/bot" 2>&1 && echo same)" same
}

# AGENTS.md に書いたコマンドの確認
check_docs() {
  is 'claude auth login' \
    "$(clean bash -c '. ~/.bashrc; claude auth login --help' 2>&1 | grep -c -- 'Usage: claude auth login')" 1

  # Nix を入れただけの状態で、git と make が使える
  is 'nix shell (git, make)' \
    "$(PATH="$NIX_PATHS:$BASE_PATH" nix shell nixpkgs#git nixpkgs#gnumake \
      --extra-experimental-features 'nix-command flakes' \
      -c bash -c 'command -v git make | sed "s|^/nix/store/[^/]*|STORE|"' 2>/dev/null)" \
    $'STORE/bin/git\nSTORE/bin/make'

  # 前の世代に戻す手順: 一覧から世代の path を取り、その activate を実行する
  local gens
  gens=$(PATH="$NIX_PATHS:$BASE_PATH" nix run ./linux#home-manager \
    --extra-experimental-features 'nix-command flakes' -- generations 2>&1)
  is 'home-manager generations' "$(grep -c -- ' id 1 -> /nix/store/' <<<"$gens")" 1
  local gen
  gen=$(sed -n 's/.* id 1 -> \([^ ]*\).*/\1/p' <<<"$gens")
  is 'home-manager generations の activate' \
    "$(test -x "$gen/activate" && echo ok || echo "$gens")" ok
}

# 環境を壊すので最後に行う
check_broken_nix() {
  mv ~/.nix-profile ~/.nix-profile.off
  ln -s /nix/does-not-exist ~/.nix-profile
  is 'プロファイルの破損 (前提: .bashrc は読める)' "$(test -r ~/.bashrc && echo ok)" ok
  is 'プロファイルの破損: 非対話の出力' "$(clean bash -c '. ~/.bashrc' 2>&1)" ''
  is 'プロファイルの破損: bash -lic' "$(clean bash -lic 'echo ok' 2>/dev/null)" ok
  is 'プロファイルの破損: 対話' "$(in_pty '' bash -l)" 'bash|bash -l / done'

  mv /nix/store /nix/store.off
  is 'Nix の破損 (前提: .bashrc のリンク先がない)' \
    "$(test -L ~/.bashrc && test ! -e ~/.bashrc && echo ok)" ok
  is 'Nix の破損: bash -lic' "$(clean bash -lic 'echo ok' 2>/dev/null)" ok
  is 'Nix の破損: 対話' "$(in_pty '' bash -l)" 'bash|bash -l / done'
}

check_all() {
  # 値を取り出すコマンドの失敗は、is の不一致として報告する
  set +e
  work=$(mktemp -d)
  write_pty_script
  check_backup
  check_make
  check_noninteractive
  check_nounset
  check_path_order
  check_interactive
  check_interactive_script
  check_broken_zsh '壊れた zsh' 'exit 1'
  check_broken_zsh '止まる zsh' 'exec sleep 1000'
  check_zsh_aliases
  check_git
  check_starship
  check_nvim
  check_runtimes
  check_ssh
  check_secrets
  check_docs
  check_broken_nix
  return "$failed"
}

# ---- ホスト ----

# ログは失敗した時だけ出す
step() {
  echo "==> $1"
  shift
  if ! "$@" >"$tmp/log" 2>&1; then
    tail -n 50 "$tmp/log" >&2
    exit 1
  fi
}

as_jigsaw() {
  docker exec -u jigsaw -e HOME=/home/jigsaw -e USER=jigsaw \
    -w /home/jigsaw/dotfiles "$container" bash linux/test.sh "$1"
}

cleanup() {
  docker rm -f "$container" >/dev/null 2>&1 || true
  rm -rf "$tmp"
}

main() {
  local repo
  repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/garden-hm-test.XXXXXX")
  container="garden-hm-test-$$"
  trap cleanup EXIT
  trap 'exit 1' INT TERM

  # worktree の .git はコンテナから参照できない場所を指すので、新しい repo を作る。
  # -f は、手元の global gitignore で漏れるのを防ぐ
  mkdir "$tmp/dotfiles"
  git -C "$repo" ls-files -z |
    COPYFILE_DISABLE=1 tar -C "$repo" --null -T - -cf - |
    tar -C "$tmp/dotfiles" -xf -
  git -C "$tmp/dotfiles" init -q
  git -C "$tmp/dotfiles" add -A -f

  step 'コンテナを起動' docker run -d --rm --init --name "$container" \
    --platform linux/amd64 debian:trixie sleep infinity
  step 'スクリプトをコピー' docker cp "$tmp/dotfiles/linux/test.sh" "$container:/tmp/test.sh"
  step 'パッケージとユーザーを準備' docker exec "$container" bash /tmp/test.sh root
  step 'dotfiles をコピー' docker cp "$tmp/dotfiles" "$container:/home/jigsaw/dotfiles"
  step '所有者を変更' docker exec "$container" chown -R jigsaw:jigsaw /home/jigsaw/dotfiles
  step 'Nix を入れて switch' as_jigsaw switch
  echo '==> 確認'
  as_jigsaw check
  echo 'すべて通った'
}

case "${1:-}" in
  '') main ;;
  root) setup_root ;;
  switch) setup_switch ;;
  check) check_all ;;
  *) echo "不明な引数: $1" >&2; exit 2 ;;
esac
