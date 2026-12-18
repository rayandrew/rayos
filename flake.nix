{
  description = "ray: a NixOS-based distro for a desktop that also hosts AI agents";

  nixConfig = {
    extra-substituters = [ "https://rayos.cachix.org" ];
    extra-trusted-public-keys = [
      "rayos.cachix.org-1:3kkttazzpJSc0aOEmYXCETxNGip2yWvm06K68bj+Qzs="
    ];
  };

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-parts.url = "github:hercules-ci/flake-parts";
    flake-parts.inputs.nixpkgs-lib.follows = "nixpkgs";
    import-tree.url = "github:vic/import-tree";
    home-manager.url = "github:nix-community/home-manager/release-26.11";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";
    disko.url = "github:nix-community/disko";
    disko.inputs.nixpkgs.follows = "nixpkgs";
    impermanence.url = "github:nix-community/impermanence";
    impermanence.inputs.nixpkgs.follows = "nixpkgs";
    impermanence.inputs.home-manager.follows = "home-manager";
    sops-nix.url = "github:Mic92/sops-nix";
    sops-nix.inputs.nixpkgs.follows = "nixpkgs";
    treefmt-nix.url = "github:numtide/treefmt-nix";
    treefmt-nix.inputs.nixpkgs.follows = "nixpkgs";
    hermes-agent.url = "github:NousResearch/hermes-agent/v1.0.6";
    # No nixpkgs follow: Hermes patches the patchelf of its own locked nixpkgs, which neither of ours has.
    hermes-agent.inputs.flake-parts.follows = "flake-parts";
    hermes-agent.inputs.home-manager.follows = "home-manager";
  };

  outputs =
    inputs: inputs.flake-parts.lib.mkFlake { inherit inputs; } (inputs.import-tree ./nix/parts);
}
