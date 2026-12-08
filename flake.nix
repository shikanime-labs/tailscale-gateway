{
  inputs = {
    automata.url = "github:shikanime-studio/automata";
    devenv.url = "github:cachix/devenv";
    devlib.url = "github:shikanime-studio/devlib";
    flake-parts.url = "github:hercules-ci/flake-parts";
    git-hooks.url = "github:cachix/git-hooks.nix";
    nixpkgs.url = "github:nixos/nixpkgs/nixpkgs-unstable";
    treefmt-nix.url = "github:numtide/treefmt-nix";
    wharf.url = "github:shikanime-labs/wharf";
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
          # The aarch64 image must build on the x86 CI runners: there is no
          # binfmt emulation there, so cross-compile the Go controller with an
          # x86 build platform. On a real aarch64 host nothing consumes this
          # package (skaffold only runs on x86 runners).
          imagePkgs =
            if system == "aarch64-linux" then
              import inputs.nixpkgs {
                localSystem = "x86_64-linux";
                crossSystem = system;
                overlays = [ (final: _prev: { go = final.go_1_27; }) ];
              }
            else
              pkgs;
          controller = imagePkgs.buildGoModule.override { go = imagePkgs.go_1_27; } {
            pname = "tailscale-gateway";
            version = "v0.1.0";
            src = cleanSource ./.;
            subPackages = [ "cmd/tailscale-gateway-controller" ];
            vendorHash = null;
            doCheck = imagePkgs.stdenv.buildPlatform.canExecute imagePkgs.stdenv.hostPlatform;
            meta = with pkgs.lib; {
              description = "Tailscale Gateway";
              homepage = "https://github.com/shikanime-studio/tailscale-gateway";
              license = licenses.asl20;
              mainProgram = "tailscale-gateway-controller";
            };
          };
        in
        {
          # treefmt's golines/goimports shell out to `go`; with go.mod at 1.27.3
          # the 1.26 default would try a network toolchain download in the
          # no-network check sandbox. Point the whole package set at go_1_27.
          _module.args.pkgs = import inputs.nixpkgs {
            inherit system;
            overlays = [ (final: _prev: { go = final.go_1_27; }) ];
          };

          devenv.shells.default = {
            imports = [
              devlib.devenvModules.go
              devlib.devenvModules.nix
              devlib.devenvModules.shell
              devlib.devenvModules.shikanime-studio
            ];

            languages.go.package = pkgs.go_1_27;

            git-hooks.hooks.gotest.excludes = [ "^e2e/*" ];
            # e2e files are gated behind the `e2e` build tag, so the default
            # lint pass sees a package with no files and aborts.
            git-hooks.hooks.golangci-lint.excludes = [ "^e2e/*" ];

            github.workflows = {
              integration.enable = true;
              nix = {
                enable = true;
                settings.setup-nix.extra-platforms = "amd64";
              };
              release.enable = true;
              skaffold = {
                enable = true;
                settings.setup-nix.extra-platforms = "amd64 arm64";
              };
            };

            packages =
              with pkgs;
              [
                kubectl
                skaffold
              ]
              ++ [ inputs.wharf.packages.${system}.default ];
          };

          packages.default = controller;

          packages.controller = imagePkgs.dockerTools.streamLayeredImage {
            name = "tailscale-gateway-controller";
            config = {
              Entrypoint = [ "${controller}/bin/tailscale-gateway-controller" ];
              Labels = {
                "org.opencontainers.image.description" =
                  "A Kubernetes controller that provisions a Tailscale-based Gateway";
                "org.opencontainers.image.documentation" =
                  "https://github.com/shikanime-studio/tailscale-gateway#readme";
                "org.opencontainers.image.licenses" = "Apache-2.0";
                "org.opencontainers.image.source" = "https://github.com/shikanime-studio/tailscale-gateway";
                "org.opencontainers.image.title" = "Tailscale Gateway Controller";
                "org.opencontainers.image.url" = "https://github.com/shikanime-studio/tailscale-gateway";
                "org.opencontainers.image.vendor" = "Shikanime Studio";
              };
            };
            meta = with pkgs.lib; {
              description = "Tailscale Gateway Controller";
              homepage = "https://github.com/shikanime-studio/tailscale-gateway";
              license = licenses.asl20;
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
