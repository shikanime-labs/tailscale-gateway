{
  inputs = {
    automata.url = "github:shikanime-labs/automata";
    devenv.url = "github:cachix/devenv";
    devlib.url = "github:shikanime-labs/devlib";
    flake-parts.url = "github:hercules-ci/flake-parts";
    git-hooks.url = "github:cachix/git-hooks.nix";
    nixpkgs.url = "github:nixos/nixpkgs/nixpkgs-unstable";
    treefmt-nix.url = "github:numtide/treefmt-nix";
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
                settings.setup-nix.extra-platforms = "amd64";
              };
            };

            packages = with pkgs; [
              kubectl
              skaffold
            ];
          };

          packages =
            let
              controller-bin = pkgs.buildGoModule.override { go = pkgs.go_1_27; } {
                pname = "tailscale-gateway";
                version = "v0.1.0";
                src = cleanSource ./.;
                subPackages = [ "cmd/tailscale-gateway-controller" ];
                vendorHash = null;
                # Static binary: the controller image carries no libc base.
                env.CGO_ENABLED = "0";
                meta = with pkgs.lib; {
                  description = "Tailscale Gateway";
                  homepage = "https://github.com/shikanime-labs/tailscale-gateway";
                  license = licenses.asl20;
                  mainProgram = "tailscale-gateway-controller";
                };
              };
            in
            {
              default = controller-bin;
            }
            // optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
              # Streamable image built by nix-containers (wharf) for Skaffold;
              # the attribute name matches the controller image's last path
              # segment so `IMAGE=... nix run github:shikanime-labs/nix-containers -- build .`
              # resolves it without an explicit --flake fragment.
              controller = pkgs.dockerTools.streamLayeredImage {
                name = "controller";
                tag = "latest";
                contents = [
                  controller-bin
                  pkgs.dockerTools.caCertificates
                  pkgs.dockerTools.fakeNss
                  pkgs.dockerTools.usrBinEnv
                ];
                config = {
                  Entrypoint = [ "/bin/tailscale-gateway-controller" ];
                  WorkingDir = "/";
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
                };
                meta = with pkgs.lib; {
                  description = "Tailscale Gateway controller container image";
                  homepage = "https://github.com/shikanime-labs/tailscale-gateway";
                  license = licenses.asl20;
                  platforms = platforms.linux;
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
