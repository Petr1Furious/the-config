{
  description = "My NixOS configuration";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs?ref=nixos-26.11";
    nixpkgs-unstable.url = "github:nixos/nixpkgs/nixos-unstable";
    agenix = {
      url = "github:ryantm/agenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    home-manager-unstable = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
    nixarr = {
      url = "github:nix-media-server/nixarr";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
    nix-darwin = {
      url = "github:nix-darwin/nix-darwin/master";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
    claude-code-nix = {
      url = "github:sadjow/claude-code-nix";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
  };

  outputs =
    inputs@{
      nixpkgs,
      nixpkgs-unstable,
      home-manager,
      home-manager-unstable,
      disko,
      nix-darwin,
      ...
    }:
    let
      mkPkgs =
        source: system:
        import source {
          inherit system;
          config.allowUnfree = true;
        };

      mkPkgsUnstable =
        system:
        (mkPkgs nixpkgs-unstable system).appendOverlays [
          inputs.claude-code-nix.overlays.default
          (_: prev: {
            pythonPackagesExtensions = prev.pythonPackagesExtensions ++ [
              (_: pyPrev: {
                # TODO: remove once fixed in nixpkgs
                fastmcp = pyPrev.fastmcp.overridePythonAttrs (old: {
                  disabledTests = (old.disabledTests or [ ]) ++ [ "test_storage_data_structure" ];
                });
              })
            ];
          })
        ];

      commonSpecialArgs = {
        inherit inputs;
      };

      mkNixosServer =
        {
          hostModules,
          homeModules ? [ ],
        }:
        let
          system = "x86_64-linux";
          specialArgs = commonSpecialArgs // {
            pkgs-unstable = mkPkgsUnstable system;
            secrets = ./secrets;
          };
        in
        nixpkgs.lib.nixosSystem {
          inherit system specialArgs;
          modules = hostModules ++ [
            home-manager.nixosModules.home-manager
            {
              home-manager.useGlobalPkgs = true;
              home-manager.useUserPackages = true;
              home-manager.extraSpecialArgs = specialArgs;
              home-manager.users.petrtsopa.imports = [
                ./home/profiles/nixos-server.nix
              ]
              ++ homeModules;
            }
          ];
        };

      mkDarwin =
        {
          hostModule,
          homeModule,
          user,
        }:
        let
          system = "aarch64-darwin";
          specialArgs = commonSpecialArgs // {
            pkgs-unstable = mkPkgsUnstable system;
          };
        in
        nix-darwin.lib.darwinSystem {
          inherit specialArgs;
          modules = [
            hostModule
            home-manager-unstable.darwinModules.home-manager
            {
              home-manager.useGlobalPkgs = true;
              home-manager.useUserPackages = true;
              home-manager.extraSpecialArgs = specialArgs;
              home-manager.users.${user} = homeModule;
            }
          ];
        };

    in
    {
      nixosConfigurations.home-server = mkNixosServer {
        hostModules = [ ./hosts/home-server ];
        homeModules = [
          {
            programs.zsh.initContent = nixpkgs.lib.mkAfter ''
              export LIBVIRT_DEFAULT_URI="qemu:///system"
            '';
          }
        ];
      };

      nixosConfigurations.potato-server = mkNixosServer {
        hostModules = [
          ./hosts/potato-server
          disko.nixosModules.disko
        ];
      };

      nixosConfigurations.mc =
        let
          system = "x86_64-linux";
          specialArgs = commonSpecialArgs // {
            pkgs-unstable = mkPkgsUnstable system;
          };
        in
        nixpkgs.lib.nixosSystem {
          inherit system specialArgs;
          modules = [
            ./hosts/mc
            home-manager.nixosModules.home-manager
            {
              home-manager.useGlobalPkgs = true;
              home-manager.useUserPackages = true;
              home-manager.extraSpecialArgs = specialArgs;
              home-manager.users.minecraft = ./home/profiles/vm.nix;
            }
          ];
        };

      darwinConfigurations."Petrs-MacBook-Pro" = mkDarwin {
        hostModule = ./hosts/potato-macbook;
        homeModule = ./home/profiles/personal-mac.nix;
        user = "petrtsopa";
      };

      packages.aarch64-linux =
        let
          pkgs = mkPkgs nixpkgs "aarch64-linux";
        in
        {
          bme688-exporter = pkgs.callPackage ./pkgs/bme688-exporter { };
          ld2410-stream = pkgs.callPackage ./pkgs/ld2410-stream { };
          pi-display = pkgs.callPackage ./pkgs/pi-display { };
        };

      homeConfigurations."experimental@mc" = home-manager.lib.homeManagerConfiguration {
        pkgs = mkPkgs nixpkgs "x86_64-linux";
        extraSpecialArgs = commonSpecialArgs // {
          pkgs-unstable = mkPkgsUnstable "x86_64-linux";
        };
        modules = [ ./hosts/mc/experimental-home.nix ];
      };

      homeConfigurations."petrtsopa@pi" = home-manager.lib.homeManagerConfiguration {
        pkgs = mkPkgs nixpkgs "aarch64-linux";
        extraSpecialArgs = commonSpecialArgs // {
          pkgs-unstable = mkPkgsUnstable "aarch64-linux";
        };
        modules = [
          ./home/profiles/pi.nix
          {
            home.username = "petrtsopa";
            home.homeDirectory = "/home/petrtsopa";
          }
        ];
      };
    };
}
