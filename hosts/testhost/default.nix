# A fake host that turns on every profile, for checks and VM tests only.
{
  networking.hostName = "testhost";
  networking.hostId = "8425e349";
  nixpkgs.hostPlatform = "x86_64-linux";

  ray = {
    user.name = "tester";
    profiles.laptop.enable = true;
    profiles.agentHost.enable = true;
    # Proves that a host can turn off one feature of a profile.
    compat.distrobox.enable = false;
  };

  boot.loader.grub.enable = false;
  fileSystems."/" = {
    device = "/dev/disk/by-label/nixos";
    fsType = "ext4";
  };

  system.stateVersion = "26.11";
}
