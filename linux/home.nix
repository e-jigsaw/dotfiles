{ lib, pkgs, nvim, ... }:
{
  home = {
    username = "jigsaw";
    homeDirectory = "/home/jigsaw";
    # 最初に入れた時のリリース番号。Home Manager を更新しても変えない
    stateVersion = "27.05";

    # git、fzf、zoxide、starship、mise は、下の module が入れる
    packages = [
      pkgs.gh
      pkgs.gnumake
      pkgs.ripgrep
      pkgs.fd
      pkgs.jq
      pkgs.tmux
      pkgs.btop
      pkgs.yazi
      pkgs.claude-code
      # repo に mise.toml がない時の既定。非対話の SSH でも使えるように、mise ではなくここで入れる
      pkgs.nodejs_24
      pkgs.bun
      nvim
    ];

    sessionVariables.EDITOR = "nvim";

    # genericLinux が入れる XCURSOR_PATH は、画面を使わないので要らない。空のリストにしても、
    # 未定義の変数を参照する行が残り、set -u で後のコマンドが実行されなくなるので、全体を消す。
    # sessionPath も同じ形で、ここで消えるので使わない (PATH は bashrcExtra で設定する)
    sessionSearchVariables = lib.mkForce { };

    # genericLinux は、この後で TERM を確認せずに参照する
    sessionVariablesExtra = lib.mkBefore ''
      export TERM="''${TERM-}"
    '';
  };

  targets.genericLinux = {
    enable = true;
    # 画面を使わないので、GPU ドライバは要らない
    gpu.enable = false;
  };

  # bash は zsh に切り替えるまでしか使わない。壊れる箇所を増やさない
  home.shell.enableBashIntegration = false;

  programs.bash = {
    enable = true;
    # ログインシェルと同じ Debian の bash を使う
    package = null;

    # `ssh garden コマンド` でも使えるように、対話判定より前で設定する
    bashrcExtra = ''
      # 中で読む nix.sh は PATH の先頭に足すので、元に戻して、継承した順番を保つ。
      # nix.sh がなくても、非対話の出力を汚さない
      __hm_path="$PATH"
      if [[ -r "$HOME/.nix-profile/etc/profile.d/hm-session-vars.sh" ]]; then
        . "$HOME/.nix-profile/etc/profile.d/hm-session-vars.sh" 2>/dev/null
      fi
      PATH="$__hm_path"
      unset __hm_path

      # 両方ある時は順番を変えない (入れ子のシェルで、先頭に足された PATH を優先する)
      if [[ ":$PATH:" != *":$HOME/.nix-profile/bin:"* || ":$PATH:" != *":/nix/var/nix/profiles/default/bin:"* ]]; then
        PATH="$HOME/.nix-profile/bin:/nix/var/nix/profiles/default/bin:$PATH"
      fi
      if [[ ":$PATH:" != *":$HOME/.local/bin:"* ]]; then
        PATH="$HOME/.local/bin:$PATH"
      fi
      # Rex: サーバの rex を PATH の先頭に置く (最後に置く)
      if [[ -n "''${REX_BIN_DIR-}" ]]; then
        PATH="$REX_BIN_DIR:$PATH"
      fi

      # .profile の nix.sh や上の設定で重複したものは、先にある方を残す
      __hm_dedupe_path() {
        local rest="$PATH:" out= dir
        while [[ -n "$rest" ]]; do
          dir="''${rest%%:*}"
          rest="''${rest#*:}"
          [[ ":$out:" == *":$dir:"* ]] || out="''${out:+$out:}$dir"
        done
        export PATH="$out"
      }
      __hm_dedupe_path
      unset -f __hm_dedupe_path

      # この後の Home Manager の対話判定は 1 を返し、`. ~/.bashrc && コマンド` や
      # set -e で後のコマンドが実行されなくなるので、先に 0 で抜ける
      [[ $- == *i* ]] || return 0
    '';

    # bash 用の設定を読む前に切り替える。
    # zsh が起動できない時や止まる時は、ログインできるように bash のまま使う。
    # 端末で普通に起動した時だけ切り替える。-c、スクリプト、--rcfile などの時に
    # 切り替えると、残りのコマンドが失われる。$0 と $# ではオプションを区別できないので、
    # 起動した時の引数を見る。読めない時や、知らない形の時は bash のまま使う
    initExtra = lib.mkMerge [
      (lib.mkOrder 50 ''
        __hm_plain_start() {
          local args=() arg
          { mapfile -d "" -t args <"/proc/$$/cmdline"; } 2>/dev/null
          case "''${args[0]-}" in
            bash | -bash | /bin/bash | /usr/bin/bash) ;;
            *) return 1 ;;
          esac
          for arg in "''${args[@]:1}"; do
            case "$arg" in
              -l | --login | -i) ;;
              *) return 1 ;;
            esac
          done
        }
        __hm_parent=
        { read -r __hm_parent <"/proc/$PPID/comm"; } 2>/dev/null
        if [[ -t 0 && -t 1 && "''${NO_ZSH-}" != 1 && "$__hm_parent" != zsh ]] && __hm_plain_start &&
          timeout -k 1 5 zsh -c exit </dev/null >/dev/null 2>&1; then
          if shopt -q login_shell; then
            exec zsh -l
          else
            exec zsh
          fi
        fi
        unset __hm_parent
        unset -f __hm_plain_start
      '')
      # genericLinux は、ここでもう一度 nix.sh を読む。PATH は設定済みなので、元に戻す
      (lib.mkBefore ''__hm_path="$PATH"'')
      (lib.mkAfter ''
        PATH="$__hm_path"
        unset __hm_path
      '')
    ];
  };

  programs.zsh = {
    enable = true;
    oh-my-zsh = {
      enable = true;
      plugins = [ "git" ];
    };
    initContent = lib.mkMerge [
      # PATH の順番は bash と同じにする (bashrcExtra)。
      # mise は、起動した時の PATH が末尾に残っていないと、プロンプトのたびに自分の
      # ディレクトリを先頭に置く。REX_BIN_DIR を先頭に保つため、mise の前に外し、後で足す
      (lib.mkBefore ''
        (( ''${path[(Ie)$HOME/.local/bin]} )) || path=("$HOME/.local/bin" $path)
        if [[ -n "''${REX_BIN_DIR-}" ]]; then
          path=("''${(@)path:#$REX_BIN_DIR}")
        fi
      '')
      (lib.mkAfter ''
        # oh-my-zsh の git plugin にも同じ名前の alias があるので、後に読む
        source ${../files/zsh/aliases.zsh}

        # Rex: サーバの rex を PATH の先頭に置く (最後に置く)
        if [[ -n "''${REX_BIN_DIR-}" ]]; then
          path=("$REX_BIN_DIR" $path)
        fi
      '')
    ];
  };

  programs.fzf.enable = true;
  programs.zoxide.enable = true;
  programs.mise.enable = true;

  programs.starship.enable = true;
  # Mac の .zshrc と同じく、ユーザー名の色だけを変える
  xdg.configFile."starship.toml".text = lib.concatMapStringsSep "\n" (
    line: if lib.hasPrefix "user_bg = " line then ''user_bg = "#79740e"'' else line
  ) (lib.splitString "\n" (builtins.readFile ../darwin/.config/starship.toml));

  programs.git = {
    enable = true;
    lfs.enable = true;
    settings = {
      core.editor = "vi";
      core.excludesfile = "${../common/dot-gitignore}";
      init.defaultBranch = "m";
      commit.gpgsign = false;
    };
    includes = [
      { path = ../files/git/aliases; }
      # 名前、メールアドレス、認証の設定。repo には入れない
      { path = "~/.gitconfig.local"; }
    ];
  };
}
