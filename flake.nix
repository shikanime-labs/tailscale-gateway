{
  description = "Kubernetes controller that exposes services on a tailnet through the Gateway API";

  inputs = {
    devenv = {
      inputs = {
        flake-parts.follows = "flake-parts";
        git-hooks.follows = "git-hooks";
        nixpkgs.follows = "nixpkgs";
      };
      url = "github:cachix/devenv";
    };

    devlib = {
      inputs = {
        devenv.follows = "devenv";
        flake-parts.follows = "flake-parts";
        git-hooks.follows = "git-hooks";
        nixpkgs.follows = "nixpkgs";
        treefmt-nix.follows = "treefmt-nix";
      };
      url = "github:shikanime-labs/devlib";
    };

    flake-parts = {
      inputs.nixpkgs-lib.follows = "nixpkgs";
      url = "github:hercules-ci/flake-parts";
    };

    git-hooks = {
      inputs.nixpkgs.follows = "nixpkgs";
      url = "github:cachix/git-hooks.nix";
    };

    nixpkgs.url = "github:nixos/nixpkgs/nixpkgs-unstable";

    treefmt-nix = {
      inputs.nixpkgs.follows = "nixpkgs";
      url = "github:numtide/treefmt-nix";
    };

    wharf = {
      inputs = {
        devenv.follows = "devenv";
        devlib.follows = "devlib";
        flake-parts.follows = "flake-parts";
        git-hooks.follows = "git-hooks";
        nixpkgs.follows = "nixpkgs";
        treefmt-nix.follows = "treefmt-nix";
      };
      url = "github:shikanime-labs/wharf";
    };
  };

  nixConfig = {
    extra-substituters = [
      "https://cachix.cachix.org"
      "https://devenv.cachix.org"
      "https://shikanime.cachix.org"
      "https://shikanime-studio.cachix.org"
    ];
    extra-trusted-public-keys = [
      "cachix.cachix.org-1:eWNHQldwUO7G2VkjpnjDbWwy4KQ/HNxht7H4SSoMckM="
      "devenv.cachix.org-1:w1cLUi8dv3hnoSPGAuibQv+f9TZLr6cv/Hm9XgU50cw="
      "shikanime.cachix.org-1:OrpjVTH6RzYf2R97IqcTWdLRejF6+XbpFNNZJxKG8Ts="
      "shikanime-studio.cachix.org-1:KxV6aDFU81wzoR9u6pF1uq0dQbUuKbodOSP8/EJHXO0="
    ];
  };

  outputs =
    inputs@{
      devenv,
      devlib,
      flake-parts,
      git-hooks,
      treefmt-nix,
      wharf,
      ...
    }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      imports = [
        devenv.flakeModule
        devlib.flakeModule
        git-hooks.flakeModule
        treefmt-nix.flakeModule
      ];

      perSystem =
        {
          lib,
          pkgs,
          system,
          ...
        }:
        with lib;
        let
          # The image is built on x86 CI runners, so the aarch64 one is
          # cross-compiled instead of emulated.
          imagePkgs =
            if system == "aarch64-linux" then
              import inputs.nixpkgs {
                crossSystem = system;
                localSystem = "x86_64-linux";
              }
            else
              pkgs;
          mkController =
            pkgs:
            pkgs.buildGoModule {
              pname = "tailscale-gateway";
              version = "v0.1.0";
              src = cleanSource ./.;
              subPackages = [ "cmd/tailscale-gateway-controller" ];
              vendorHash = null;
              doCheck = pkgs.stdenv.buildPlatform.canExecute pkgs.stdenv.hostPlatform;
              meta = {
                description = "Tailscale Gateway";
                homepage = "https://github.com/shikanime-labs/tailscale-gateway";
                license = licenses.asl20;
                mainProgram = "tailscale-gateway-controller";
              };
            };
        in
        {
          devenv.shells.default = {
            imports = [
              devlib.devenvModules.go
              devlib.devenvModules.nix
              devlib.devenvModules.shell
            ];

            git-hooks.hooks.gotest.excludes = [ "^e2e/*" ];
            # e2e files are gated behind the `e2e` build tag, so the default
            # lint pass sees a package with no files and aborts.
            git-hooks.hooks.golangci-lint.excludes = [ "^e2e/*" ];

            packages = [
              pkgs.kubectl
              pkgs.skaffold
              wharf.packages.${system}.default
            ];
          };

          packages = {
            default = mkController pkgs;
          }
          // optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
            controller = imagePkgs.dockerTools.streamLayeredImage {
              name = "tailscale-gateway-controller";
              contents = [ imagePkgs.dockerTools.caCertificates ];
              config = {
                Entrypoint = [ (getExe (mkController imagePkgs)) ];
                Labels = {
                  "org.opencontainers.image.description" =
                    "A Kubernetes controller that provisions a Tailscale-based Gateway";
                  "org.opencontainers.image.documentation" =
                    "https://github.com/shikanime-labs/tailscale-gateway#readme";
                  "org.opencontainers.image.licenses" = "Apache-2.0";
                  "org.opencontainers.image.source" = "https://github.com/shikanime-labs/tailscale-gateway";
                  "org.opencontainers.image.title" = "Tailscale Gateway Controller";
                  "org.opencontainers.image.url" = "https://github.com/shikanime-labs/tailscale-gateway";
                  "org.opencontainers.image.vendor" = "Shikanime Studio";
                };
                User = "65532:65532";
              };
            };
          };
        };

      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];
    };
}
