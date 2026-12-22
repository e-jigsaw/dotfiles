# If you come from bash you might have to change your $PATH.
# export PATH=$HOME/bin:/usr/local/bin:$PATH

# 履歴。/etc/zshrc (nix-darwin) は 2000 件に絞るので、上書きする
HISTSIZE=50000
SAVEHIST=10000

# 貼り付けたコマンドの # をコメントとして扱う
setopt interactivecomments
# !! などは、展開した結果を見てから実行する
setopt hist_verify

# / や - を単語の区切りにする (Ctrl-W など)
WORDCHARS=''

export PAGER=less
export LESS=-R

# 入力済みの文字列で始まる履歴を上下キーでたどる
autoload -Uz up-line-or-beginning-search down-line-or-beginning-search
zle -N up-line-or-beginning-search
zle -N down-line-or-beginning-search
bindkey '^[[A' up-line-or-beginning-search
bindkey '^[OA' up-line-or-beginning-search
bindkey '^[[B' down-line-or-beginning-search
bindkey '^[OB' down-line-or-beginning-search
bindkey '^[[3~' delete-char

# 現在のディレクトリをターミナルに伝える (OSC 7)
autoload -Uz add-zsh-hook
_report_cwd() {
  setopt localoptions extendedglob nomultibyte
  local match mbegin mend
  printf '\e]7;file://%s%s\e\\' "$HOST" "${PWD//(#m)[^a-zA-Z0-9\/_.~-]/%${(l:2::0:)$(([##16]#MATCH))}}"
}
add-zsh-hook precmd _report_cwd

# User configuration

# export MANPATH="/usr/local/man:$MANPATH"

# You may need to manually set your language environment
export LANG=en_US.UTF-8

# Preferred editor for local and remote sessions
export EDITOR=vi

# Compilation flags
# export ARCHFLAGS="-arch x86_64"

source "${${(%):-%x}:A:h:h}/files/zsh/aliases.zsh"
alias -g @c="| pbcopy"
alias agy='GIT_CONFIG_GLOBAL=$HOME/.gitconfig.gemini agy'

export GPG_TTY=$(tty)

# bun completions
[ -s "/Users/jigsaw/.bun/_bun" ] && source "/Users/jigsaw/.bun/_bun"

# bun
export BUN_INSTALL="$HOME/.bun"
export PATH="$BUN_INSTALL/bin:$PATH"

# op
export OP_BIOMETRIC_UNLOCK_ENABLED=true

# The next line updates PATH for the Google Cloud SDK.
if [ -f '/usr/local/lib/google-cloud-sdk/path.zsh.inc' ]; then . '/usr/local/lib/google-cloud-sdk/path.zsh.inc'; fi

# The next line enables shell command completion for gcloud.
if [ -f '/usr/local/lib/google-cloud-sdk/completion.zsh.inc' ]; then . '/usr/local/lib/google-cloud-sdk/completion.zsh.inc'; fi

# Added by LM Studio CLI tool (lms)
export PATH="$PATH:/Users/jigsaw/.cache/lm-studio/bin"

# Added by Antigravity
export PATH="/Users/jigsaw/.antigravity/antigravity/bin:$PATH"

eval "$(mise activate zsh)"

() {
  local src=$HOME/.config/starship.toml
  local -a expr
  [[ $USER == jigsaw ]] && expr+=(-e 's/^user_bg = .*/user_bg = "#79740e"/')
  [[ ${HOST%%.*} == JigsawStudio ]] && expr+=(-e 's/^host_bg = .*/host_bg = "#427b58"/')
  (( $#expr )) || return
  local dst=${XDG_CACHE_HOME:-$HOME/.cache}/starship/config-$USER-${HOST%%.*}.toml
  if [[ ! -f $dst || $src -nt $dst ]]; then
    mkdir -p ${dst:h}
    sed "${expr[@]}" $src > $dst.$$ && mv $dst.$$ $dst
  fi
  export STARSHIP_CONFIG=$dst
}

eval "$(starship init zsh)"

export PATH="$HOME/go/bin:$PATH"
export PATH="$HOME/.local/bin:$PATH"

tau() {
  PHOENIX_COLLECTOR_ENDPOINT="${PHOENIX_COLLECTOR_ENDPOINT:-http://192.168.1.108:4318}" \
  PI_PHOENIX_PROJECT="${PI_PHOENIX_PROJECT:-pi}" \
    command tau "$@"
}

if [[ -f "$HOME/dev/jigsaw-sandbox/shell/iris.zsh" ]]; then
  source "$HOME/dev/jigsaw-sandbox/shell/iris.zsh"
fi

# Added by Antigravity CLI installer
export PATH="/Users/jigsaw/.local/bin:$PATH"

# >>> grok installer >>>
export PATH="$HOME/.grok/bin:$PATH"
fpath=(~/.grok/completions/zsh $fpath)
# <<< grok installer <<<

# 補完。fpath を足し終えてから読む。compinit、carapace、fzf-tab、fzf の順番を変えない
# /etc/zshrc の compinit とは fpath が違うので、dump を分ける
mkdir -p "${XDG_CACHE_HOME:-$HOME/.cache}/zsh"
autoload -Uz compinit && compinit -d "${XDG_CACHE_HOME:-$HOME/.cache}/zsh/zcompdump"
zstyle ':completion:*' matcher-list 'm:{[:lower:][:upper:]}={[:upper:][:lower:]}' 'r:|=*' 'l:|=* r:|=*'
zstyle ':completion:*' menu no
zstyle ':completion:*:descriptions' format '[%d]'
if (( $+commands[carapace] )); then
  export CARAPACE_MATCH=1  # 大文字小文字を区別しない
  source <(carapace _carapace zsh)
fi
if (( $+commands[fzf] )); then
  if [[ -f /run/current-system/sw/share/fzf-tab/fzf-tab.plugin.zsh ]]; then
    source /run/current-system/sw/share/fzf-tab/fzf-tab.plugin.zsh
  fi
  source <(fzf --zsh)
fi

eval "$(zoxide init zsh)"

# rexurrect: record each Rex block's last command
if [ -f /opt/homebrew/share/rexurrect/rexurrect.plugin.zsh ]; then
    source /opt/homebrew/share/rexurrect/rexurrect.plugin.zsh
fi

if [ -n "$REX_BIN_DIR" ]; then
    export PATH="$REX_BIN_DIR:$PATH"
fi
