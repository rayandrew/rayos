# The Hermes memory plugin of Hindsight, plus the client it imports.
# Build it with the Hermes interpreter: callPackage this with `python3Packages = hermes.python.pkgs`.
{
  lib,
  fetchFromGitHub,
  stdenvNoCC,
  python3Packages,
}:
let
  version = "1.3.2";
  src = fetchFromGitHub {
    owner = "vectorize-io";
    repo = "hindsight";
    rev = "v${version}";
    sparseCheckout = [
      "hindsight-clients/python"
      "hindsight-integrations/hermes"
    ];
    hash = "sha256-f8T/rgLsh/JThQurjmAfsCTK+pOltR8ZBwt+ja+PBtc=";
  };

  # Its dependencies are all in the Hermes venv already, and Hermes refuses an extra that ships a second copy.
  client = python3Packages.buildPythonPackage {
    pname = "hindsight-client";
    inherit version src;
    sourceRoot = "${src.name}/hindsight-clients/python";
    pyproject = true;
    build-system = [ python3Packages.hatchling ];
    dontCheckRuntimeDeps = true;
  };
in
# Hermes finds a memory provider by its directory name, which the service takes from pname.
stdenvNoCC.mkDerivation {
  pname = "hindsight";
  inherit version src;
  dontBuild = true;
  # No pyproject.toml: from it Hermes would try to install hindsight-embed, which local_external does not use.
  installPhase = ''
    runHook preInstall
    mkdir -p $out
    cp hindsight-integrations/hermes/*.py hindsight-integrations/hermes/plugin.yaml $out/
    runHook postInstall
  '';
  passthru = { inherit client; };
  meta = {
    description = "Hindsight memory provider for Hermes";
    license = lib.licenses.mit;
  };
}
