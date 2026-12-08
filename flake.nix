rec {
  description = "bot190's system flake";

  nixConfig = {
    extra-substituters = [
      "https://cache.numtide.com"
    ];
    extra-trusted-public-keys = [
      "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
      "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
    ];
  };

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    # home-manager, used for managing user configuration
    llm-agents.url = "github:numtide/llm-agents.nix";
    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      # The `follows` keyword in inputs is used for inheritance.
      # Here, `inputs.nixpkgs` of home-manager is kept consistent with
      # the `inputs.nixpkgs` of the current flake,
      # to avoid problems caused by different versions of nixpkgs.
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Neovim configured through Home Manager (shared/programs/neovim.nix).
    # Its release branch tracks the nixpkgs release above.
    nixvim = {
      url = "github:nix-community/nixvim/nixos-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Public SSH keys registered on GitHub; refresh with `nix flake update github-keys`.
    github-keys = {
      url = "file+https://github.com/bot190.keys";
      flake = false;
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      home-manager,
      llm-agents,
      github-keys,
      nixvim,
      ...
    }:
    let
      linux_system = "x86_64-linux";

      # Gives Home Manager modules the flake inputs shared/terminal.nix uses,
      # so it can be imported from other flakes without extraSpecialArgs.
      terminalModule = {
        key = "dotfiles#homeModules.terminal";
        imports = [
          ./shared/terminal.nix
          nixvim.homeModules.nixvim
        ];
        _module.args = { inherit llm-agents github-keys; };
      };

      # Home Manager as a NixOS module, so `nixos-rebuild switch` deploys the
      # user configuration too. Hosts set home-manager.users.ben.
      homeManagerModule = {
        imports = [ home-manager.nixosModules.home-manager ];
        home-manager.useGlobalPkgs = true;
        home-manager.useUserPackages = true;
        # Preserve files that predate Home Manager when first taking
        # ownership of them (notably the existing Niri configuration).
        home-manager.backupFileExtension = "hm-backup";
      };
    in
    {
      # Building blocks for hosts defined here and in other (private) flakes
      # that take this one as an input.
      nixosModules = {
        # Nix settings, the homelab CA, and an extendable unfree allowlist.
        common =
          { config, lib, ... }:
          {
            # Unfree packages are allowed by name. Hosts append to this list
            # (e.g. a GPU host adds the NVIDIA driver and CUDA libraries).
            options.dotfiles.allowedUnfree = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [ ];
              description = "Names (lib.getName) of unfree packages this host may install.";
            };

            config = {
              nix.settings = nixConfig;
              dotfiles.allowedUnfree = [
                "1password"
                "1password-cli"
                "vscode"
                "obsidian"
              ];
              nixpkgs.config.allowUnfreePredicate =
                pkg: builtins.elem (lib.getName pkg) config.dotfiles.allowedUnfree;

              security.pki.certificateFiles = [ ./shared/cert.pem ];
            };
          };

        home-manager = homeManagerModule;
      };

      homeModules = {
        terminal = terminalModule;
      };

      nixosConfigurations = {
        ingvar = nixpkgs.lib.nixosSystem {
          modules = [
            ./ingvar/configuration.nix
            self.nixosModules.common
            homeManagerModule
            {
              home-manager.extraSpecialArgs = {
                inherit llm-agents github-keys;
              };
              home-manager.sharedModules = [ nixvim.homeModules.nixvim ];
              home-manager.users.ben = import ./ingvar/home.nix;
            }
          ];
        };
      };

      # Generic standalone Home Manager profile for non-NixOS Linux machines.
      homeConfigurations = {
        ben = home-manager.lib.homeManagerConfiguration {
          pkgs = nixpkgs.legacyPackages.${linux_system};
          modules = [
            terminalModule
            {
              home.username = "ben";
              home.homeDirectory = "/home/ben";
              home.stateVersion = "25.05";
              nixpkgs.config.allowUnfree = true;
            }
          ];
        };
      };

      formatter.${linux_system} = nixpkgs.legacyPackages.${linux_system}.nixfmt-tree;

      # `nix flake check` runs these; CI runs nothing else.
      checks.${linux_system} =
        let
          pkgs = nixpkgs.legacyPackages.${linux_system};
          inherit (pkgs) lib;

          # Home Manager configs whose shell init files get syntax-checked.
          homes = {
            standalone = self.homeConfigurations.ben.config;
            ingvar = self.nixosConfigurations.ingvar.config.home-manager.users.ben;
          };
          shellFiles = [
            ".bashrc"
            ".bash_profile"
            ".profile"
          ];
        in
        {
          # Evaluates every configuration without building it. Catches option
          # errors, and files that only exist untracked in a local checkout.
          eval = pkgs.writeText "eval-configs" (
            builtins.unsafeDiscardStringContext ''
              ${self.nixosConfigurations.ingvar.config.system.build.toplevel.drvPath}
              ${self.homeConfigurations.ben.activationPackage.drvPath}
            ''
          );

          format = pkgs.runCommand "nixfmt-check" { nativeBuildInputs = [ pkgs.nixfmt ]; } ''
            find ${self} -name '*.nix' -exec nixfmt --check {} +
            touch $out
          '';

          # Shell snippets embedded in Nix strings. Building .bashrc also runs
          # Home Manager's own syntax check; the profiles get none otherwise.
          bash-syntax = pkgs.runCommand "bash-syntax" { } ''
            ${lib.concatStrings (
              lib.mapAttrsToList (
                name: home:
                lib.concatMapStrings (file: ''
                  echo "${name}: ${file}"
                  ${lib.getExe pkgs.bash} -n ${home.home.file.${file}.source}
                '') shellFiles
              ) homes
            )}
            touch $out
          '';
        };
    };
}
