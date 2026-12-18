{
  lib,
  buildNpmPackage,
  fetchFromGitHub,
  makeWrapper,
  nodejs_22,
  camoufox,
}:

buildNpmPackage (finalAttrs: {
  pname = "camofox-browser";
  version = "2.5.0";

  src = fetchFromGitHub {
    owner = "redf0x1";
    repo = "camofox-browser";
    tag = "v${finalAttrs.version}";
    hash = "sha256-PlrBJa/SDYEVDULwkVSnLhan9nGCKUw4h9g6GcFr8NQ=";
  };

  npmDepsHash = "sha256-ZljqQZTZKDxBPiP4DrmRPY4LHQ5zfXq8KIKTtapcH94=";
  nodejs = nodejs_22;

  nativeBuildInputs = [ makeWrapper ];

  # The postinstall step downloads a browser; the package uses the pinned camoufox instead.
  env = {
    PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD = "1";
    SCARF_ANALYTICS = "false";
  };

  postInstall = ''
    wrapProgram $out/bin/camofox-browser \
      --set-default CAMOUFOX_INSTALL_DIR ${camoufox}/lib/camoufox \
      --set PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD 1 \
      --set-default NODE_ENV production
  '';

  passthru = { inherit camoufox; };

  meta = {
    description = "REST server that drives the Camoufox browser for AI agents";
    homepage = "https://github.com/redf0x1/camofox-browser";
    license = lib.licenses.mit;
    platforms = [ "x86_64-linux" ];
    mainProgram = "camofox-browser";
  };
})
