{ pkgs, self, ... }: {
  environment.systemPackages = with pkgs; [
    git
    ripgrep
    fastfetch
    codex
    starship
    ffmpeg
    fzf
    gemini-cli
    gh
    git-lfs
    gnused
    gnupg
    gnutls
    go
    kubernetes-helm
    imagemagick
    jq
    mysql84
    pinentry_mac
    rustc
    cargo
    clippy
    cmake
    stow
    tailscale
    tmux
    unar
    wget
    awscli2
    carapace
    poppler-utils
    yazi
    zoxide
    zsh-fzf-tab
    # o/garden の秘密を暗号化する
    sops
    age
  ];

  # zsh-fzf-tab は share/fzf-tab 配下のみ持つので pathsToLink に足さないと
  # systemPackages に入れても /run/current-system/sw に展開されない
  environment.pathsToLink = [ "/share/fzf-tab" ];

  nix.settings.experimental-features = "nix-command flakes";

  nixpkgs.config.allowUnfree = true;

  system.stateVersion = 5;

  nix.enable = false;

  system.defaults = {
    dock.autohide = true;
    finder.AppleShowAllFiles = true;
    NSGlobalDomain.KeyRepeat = 2;
  };

  fonts.packages = with pkgs; [
    nerd-fonts.hack
    nerd-fonts.fira-code
  ];

  homebrew = {
    enable = true;
    onActivation = {
      cleanup = "zap";
    };
    taps = [
      "1password/tap"
      "cemcatik/tap"
    ];
    brews = [
      "forgejo-cli"
      "mise"
      "cemcatik/tap/rexurrect"
    ];
    casks = [
      "1password-cli"
      "ghostty"
    ];
  };
}
