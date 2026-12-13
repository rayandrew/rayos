{ config, lib, ... }:
let
  inherit (config.ray.user) name;
in
{
  options.ray.user.name = lib.mkOption {
    type = lib.types.str;
    description = "Login name of the owner. The host must set it.";
  };

  config = {
    users.users.${name} = {
      isNormalUser = true;
      extraGroups = [ "wheel" ];
    };

    home-manager = {
      useGlobalPkgs = true;
      useUserPackages = true;
      users.${name}.home.stateVersion = lib.mkDefault config.system.stateVersion;
    };
  };
}
