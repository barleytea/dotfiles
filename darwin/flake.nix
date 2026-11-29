{
  description = "Flake for Darwin (macOS)";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/3ec636362e1816bc2f0888fa0fa2c69f1bc9e504";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nix-darwin = {
      url = "github:LnL7/nix-darwin";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixvim-config = {
      # Avoid path input escaping flake root during pure evaluation.
      url = "git+file:..?dir=nixvim";
      flake = true;
    };
    dotfiles-shared = {
      # 共通 HM モジュール群（modules/ 以下を直接参照）
      url = "git+file:..?dir=modules";
      flake = false;
    };
    ai-guardrails = {
      # レビュースキル等のガードレール（instruction ファイルは dotfiles 側で管理するため無効化）
      url = "github:barleytea/ai-guardrails";
    };
    hunk = {
      url = "github:modem-dev/hunk";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = {
    self,
    nixpkgs,
    home-manager,
    nix-darwin,
    nixvim-config,
    dotfiles-shared,
    ai-guardrails,
    hunk,
  } @ inputs: let
    darwinSystems = [
      "aarch64-darwin"
    ];
    hostSystem =
      if builtins ? currentSystem
      then builtins.currentSystem
      else null;
    system =
      if hostSystem != null && builtins.elem hostSystem darwinSystems
      then hostSystem
      else "aarch64-darwin"; # Default to Apple Silicon Mac

    pkgs = nixpkgs.legacyPackages.${system};

    # Override to skip tests
    nixpkgsWithOverlays = import nixpkgs {
      inherit system;
      config = {
        allowUnfree = true;
      };
      overlays = [
        (final: prev: {
          haskellPackages = prev.haskellPackages.override {
            overrides = hfinal: hprev: {
              system-fileio = hprev.system-fileio.overrideAttrs (oldAttrs: {
                doCheck = false;
              });
              persistent-sqlite = hprev.persistent-sqlite.overrideAttrs (oldAttrs: {
                doCheck = false;
              });
            };
          };
        })
      ];
    };

    # darwin設定用のヘルパー関数
    mkDarwinConfig = modules: nix-darwin.lib.darwinSystem {
      inherit system;
      modules = modules;
    };

    mkHomeConfig = modules: home-manager.lib.homeManagerConfiguration {
      pkgs = nixpkgsWithOverlays;
      extraSpecialArgs = { inherit inputs; };
      modules = modules;
    };
  in {
    homeConfigurations = {
      home = mkHomeConfig [
        ./home-manager/default.nix
      ];
      ci = mkHomeConfig [
        ./home-manager/default.nix
        # CIでは設定評価を優先し、GUIアプリ等の大型パッケージはビルド対象から外す
        ({lib, ...}: {
          home.packages = lib.mkForce [];
        })
      ];
    };

    darwinConfigurations = {
      all = mkDarwinConfig [ ./default.nix ];
      homebrew = mkDarwinConfig [ ./homebrew/default.nix ];
      homebrew-personal = mkDarwinConfig [
        ./homebrew/default.nix
        ./homebrew/personal.nix
      ];
      system = mkDarwinConfig [ ./system/default.nix ];
    };
  };
}
