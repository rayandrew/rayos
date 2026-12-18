{
  lib,
  buildNpmPackage,
  fetchFromGitHub,
  nodejs_22,
}:

buildNpmPackage (finalAttrs: {
  pname = "camofox-mcp";
  version = "1.17.0";

  src = fetchFromGitHub {
    owner = "redf0x1";
    repo = "camofox-mcp";
    tag = "v${finalAttrs.version}";
    hash = "sha256-gCkV3A9LGXI2For8wqsg2B2SQ/lRtPyHlP1jK2Xyx7Y=";
  };

  npmDepsHash = "sha256-Epg4GLzpRHu6ZBGxiufFrt1jQ2lZHKgHd0adnKOsths=";
  nodejs = nodejs_22;

  meta = {
    description = "MCP server for the camofox-browser REST API, over stdio or HTTP";
    homepage = "https://github.com/redf0x1/camofox-mcp";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
    mainProgram = "camofox-mcp";
  };
})
