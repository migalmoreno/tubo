{
  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    systems.url = "github:nix-systems/default";
    flake-parts.url = "github:hercules-ci/flake-parts";
    process-compose-flake.url = "github:Platonic-Systems/process-compose-flake";
    services-flake.url = "github:juspay/services-flake";
    clj-nix.url = "github:jlesquembre/clj-nix";
  };
  outputs =
    inputs:
    inputs.flake-parts.lib.mkFlake { inherit inputs; } (
      { self, ... }:
      {
        systems = import inputs.systems;
        imports = [ inputs.process-compose-flake.flakeModule ];
        flake.nixosModules.default =
          { lib, pkgs, ... }:
          {
            imports = [ ./nix/module.nix ];
            services.tubo = {
              backendPackage = lib.mkDefault self.packages.${pkgs.stdenv.hostPlatform.system}.backend;
              frontendPackage = lib.mkDefault self.packages.${pkgs.stdenv.hostPlatform.system}.frontend;
              bgHelperPackage = lib.mkDefault self.packages.${pkgs.stdenv.hostPlatform.system}.bg-helper;
            };
          };
        perSystem =
          { config, pkgs, ... }:
          let
            tubo = import ./nix/packages.nix {
              inherit pkgs;
              cljNix = inputs.clj-nix;
              src = ./.;
            };
          in
          {
            packages = {
              inherit (tubo) backend frontend bg-helper;
            };
          }
          // import ./nix/dev.nix {
            inherit config pkgs inputs;
          };
      }
    );
}
