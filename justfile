default:
    @just --list

fmt:
    nix fmt

check:
    nix flake check -L

smoke:
    nix build .#vmTests.smoke -L

boxes:
    nix build .#vmTests.boxes -L

services:
    nix build .#vmTests.hermes .#vmTests.hindsight .#vmTests.bot-host .#vmTests.camoufox -L

# Converges one OS kind in a real Incus box. Needs incus and the internet.
box-matrix kind:
    nix build .#boxMatrix -o result-matrix
    rm -rf .box-matrix && cp -rL result-matrix .box-matrix
    bash .box-matrix/box-matrix.sh {{kind}} .box-matrix

# Converges docker, t3, the dev tools and the coding agents in a real Incus box.
box-features:
    nix build .#boxMatrix -o result-matrix
    rm -rf .box-matrix && cp -rL result-matrix .box-matrix
    bash .box-matrix/box-features.sh .box-matrix

# The box service with real distro images. The driver runs outside the sandbox for the internet.
boxes-online:
    nix build .#vmTests.boxes-online.driver -o result-online
    ./result-online/bin/nixos-test-driver
