{ config, lib, ... }:
let
  cfg = config.ray.network.ssh;
in
{
  options.ray.network.ssh = {
    enable = lib.mkEnableOption "an SSH server that takes keys only";
    authorizedKeys = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Public keys that may log in as the owner.";
    };
  };

  config = lib.mkIf cfg.enable {
    services.openssh = {
      enable = true;
      settings = {
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
        PermitRootLogin = "no";
      };
    };
    users.users.${config.ray.user.name}.openssh.authorizedKeys.keys = cfg.authorizedKeys;
  };
}
