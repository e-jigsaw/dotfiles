{ pkgs, herdr, ... }: {
  nixpkgs.hostPlatform = "aarch64-darwin";

  users.users.jigsaw = {
    name = "jigsaw";
    home = "/Users/jigsaw";
  };
  system.primaryUser = "jigsaw";

  environment.systemPackages = with pkgs; [
    age
    asciinema
    asciinema-agg
    ghq
    # iPhone のシステムログを読む (idevicesyslog)
    libimobiledevice
    nomad
    sops
    vhs
    yt-dlp
    # flake input (github:herdrdev/herdr) から渡される
    herdr
    (callPackage ../packages/tau.nix { })
  ];

  homebrew.casks = [
    "db-browser-for-sqlite"
    "google-chrome"
    "openscad"
    "visual-studio-code"
  ];
}
