# A fake host that turns on every profile, for checks and VM tests only.
{
  networking.hostName = "testhost";
  networking.hostId = "8425e349";

  ray = {
    user.name = "tester";
    profiles.laptop.enable = true;
    profiles.agentHost.enable = true;
    # Proves that a host can turn off one feature of a profile.
    compat.distrobox.enable = false;
  };

  system.stateVersion = "26.11";
}
