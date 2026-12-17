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

# Converges one OS kind in a real Incus box. Needs incus and the internet.
box-matrix kind:
    nix build .#boxMatrix -o result-matrix
    rm -rf .box-matrix && cp -rL result-matrix .box-matrix
    bash .box-matrix/box-matrix.sh {{kind}} .box-matrix
