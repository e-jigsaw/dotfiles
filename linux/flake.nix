{
  description = "garden (Debian) の Home Manager 設定";
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    home-manager.url = "github:nix-community/home-manager";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";
    # nixpkgs-unstable を使うので nixvim も unstable 追従の main に合わせる
    nixvim.url = "github:nix-community/nixvim";
    nixvim.inputs.nixpkgs.follows = "nixpkgs";
    # 秘密の復号と配置 (secrets.nix)
    sops-nix.url = "github:Mic92/sops-nix";
    sops-nix.inputs.nixpkgs.follows = "nixpkgs";
  };
  outputs = { nixpkgs, home-manager, nixvim, sops-nix, ... }:
  let
    system = "x86_64-linux";
    pkgs = import nixpkgs {
      inherit system;
      config.allowUnfreePredicate = pkg: nixpkgs.lib.getName pkg == "claude-code";
    };
  in
  {
    homeConfigurations."jigsaw@garden" = home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      modules = [
        sops-nix.homeManagerModules.sops
        ./home.nix
        ./secrets.nix
      ];
      extraSpecialArgs = {
        # Mac と同じ設定の Neovim
        nvim = nixvim.legacyPackages.${system}.makeNixvimWithModule {
          inherit pkgs;
          module = ../darwin/.config/nix-darwin/nvim;
        };
      };
    };

    # 初回の switch から、lock したバージョンの CLI を使う
    packages.${system}.home-manager = home-manager.packages.${system}.home-manager;
  };
}
