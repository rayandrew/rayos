{ inputs, ... }:
{
  flake = {
    # The key lets a config import both outputs without declaring the options twice.
    nixosModules.services = {
      key = "rayos#nixosModules.services";
      imports = [
        (inputs.import-tree ../../modules/features/services)
        ../../modules/profiles/bot-host.nix
      ];
      _module.args.rayInputs = inputs;
    };

    nixosModules.default = {
      imports = [
        inputs.home-manager.nixosModules.home-manager
        inputs.disko.nixosModules.disko
        inputs.impermanence.nixosModules.impermanence
        inputs.sops-nix.nixosModules.sops
        (inputs.import-tree ../../modules)
        inputs.self.nixosModules.services
      ];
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
