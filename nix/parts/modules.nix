{ inputs, ... }:
{
  flake = {
    nixosModules.default = {
      imports = [
        inputs.home-manager.nixosModules.home-manager
        inputs.disko.nixosModules.disko
        inputs.impermanence.nixosModules.impermanence
        inputs.sops-nix.nixosModules.sops
        (inputs.import-tree ../../modules)
      ];
      _module.args.rayInputs = inputs;
    };

    lib.mkHost =
      {
        modules,
        specialArgs ? { },
      }:
      inputs.nixpkgs.lib.nixosSystem {
        inherit specialArgs;
        modules = [ inputs.self.nixosModules.default ] ++ modules;
      };
  };
}
