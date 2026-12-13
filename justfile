default:
    @just --list

fmt:
    nix fmt

check:
    nix flake check -L

smoke:
    nix build .#vmTests.smoke -L
