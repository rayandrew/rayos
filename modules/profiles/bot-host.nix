{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.ray.profiles.botHost;
  hermes = config.ray.services.hermes;
  hindsight = config.ray.services.hindsight;
  camoufox = config.ray.services.camoufox;
  inherit (lib) mkDefault mkIf;

  isLoopback = host: host == "localhost" || host == "::1" || lib.hasPrefix "127." host;
  # Clients reach a wildcard bind on loopback. An IPv6 literal needs brackets in a URL.
  urlHost =
    host:
    if host == "0.0.0.0" then
      "127.0.0.1"
    else if host == "::" then
      "[::1]"
    else if lib.hasInfix ":" host then
      "[${host}]"
    else
      host;

  plugin = pkgs.callPackage ../../nix/packages/hindsight-hermes.nix {
    python3Packages = hermes.package.python.pkgs;
  };

  browserTokenVar = "CAMOUFOX_MCP_TOKEN";
in
{
  options.ray.profiles.botHost = {
    enable = lib.mkEnableOption "the bot host profile: Hermes bots with safe defaults";
    memory.enable = lib.mkEnableOption "Hindsight memory for every bot by default";
    browser.enable = lib.mkEnableOption "the Camoufox browser as the `camoufox` MCP server; bots opt in with `mcp = [ \"camoufox\" ]`";
  };

  config = mkIf cfg.enable (
    lib.mkMerge [
      {
        ray.services.hermes = {
          enable = mkDefault true;
          botDefaults = {
            disabledToolsets = mkDefault [
              "terminal"
              "file"
              "code_execution"
              "browser"
              "computer_use"
              "cronjob"
              "delegation"
              "skills"
              "kanban"
              "vision"
            ];
            slack.allowBots = mkDefault "none";
            slack.unauthorizedDm = mkDefault "ignore";
          };
        };
      }

      (mkIf cfg.memory.enable {
        ray.services.hindsight.enable = mkDefault true;
        ray.services.hermes = {
          botDefaults.memory.hindsight = mkDefault true;
          hindsight.url = mkDefault "http://${urlHost hindsight.host}:${toString hindsight.port}";
          hindsight.apiKeyFile = mkDefault hindsight.apiKeyFile;
          extraPlugins = [ plugin ];
          extraPythonPackages = [ plugin.client ];
        };
        # Hermes drops an MCP or memory server that does not answer at its start.
        systemd.services.hermes = {
          wants = [ "hindsight.service" ];
          after = [ "hindsight.service" ];
        };
        assertions = [
          {
            assertion = isLoopback hindsight.host || hindsight.apiKeyFile != null;
            message = "ray.profiles.botHost.memory: Hindsight on ${hindsight.host} beyond loopback needs ray.services.hindsight.apiKeyFile.";
          }
          {
            assertion = hindsight.apiKeyFile == null || hermes.hindsight.apiKeyFile != null;
            message = "ray.profiles.botHost.memory: Hindsight asks for an API key, so set ray.services.hermes.hindsight.apiKeyFile.";
          }
        ];
      })

      (mkIf cfg.browser.enable {
        ray.services.camoufox.enable = mkDefault true;
        systemd.services.hermes = {
          wants = [ "camoufox-mcp.service" ];
          after = [ "camoufox-mcp.service" ];
        };
        ray.services.hermes.mcpServers.camoufox = {
          url = mkDefault "http://${urlHost camoufox.mcp.host}:${toString camoufox.mcp.port}/mcp";
          headers = mkIf (camoufox.mcp.tokenFile != null) {
            Authorization = mkDefault "Bearer \${${browserTokenVar}}";
          };
          secretFiles = mkIf (camoufox.mcp.tokenFile != null) {
            ${browserTokenVar} = mkDefault camoufox.mcp.tokenFile;
          };
        };
        assertions = [
          {
            assertion = camoufox.mcp.tokenFile == null || hermes.mcpServers.camoufox.secretFiles != { };
            message = "ray.profiles.botHost.browser: the Camoufox MCP needs a token, so ray.services.hermes.mcpServers.camoufox.secretFiles must hold it.";
          }
        ];
      })
    ]
  );
}
