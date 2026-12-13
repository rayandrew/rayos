{ lib, flake-parts-lib, ... }:
{
  options.perSystem = flake-parts-lib.mkPerSystemOption (
    { config, ... }:
    {
      options.vmTests = lib.mkOption {
        type = lib.types.lazyAttrsOf lib.types.package;
        default = { };
        description = "NixOS VM tests. They need /dev/kvm, so they stay out of checks.";
      };
      config.legacyPackages.vmTests = config.vmTests;
    }
  );
}
