{
  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    substituters = [ "https://rayos.cachix.org" ];
    trusted-public-keys = [
      "rayos.cachix.org-1:3kkttazzpJSc0aOEmYXCETxNGip2yWvm06K68bj+Qzs="
    ];
  };
}
