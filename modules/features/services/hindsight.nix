{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib)
    types
    mkOption
    mkIf
    optional
    optionalAttrs
    optionalString
    ;
  cfg = config.ray.services.hindsight;
  package = pkgs.callPackage ../../../nix/packages/hindsight.nix { };
  secret =
    description:
    mkOption {
      inherit description;
      type = types.nullOr (
        types.addCheck (types.strMatching "/[^\n\t]+") (p: !(lib.hasPrefix builtins.storeDir p))
      );
      default = null;
    };
  localDB = cfg.database.createLocally;
  dbUnits = optional localDB "postgresql-setup.service";
  model = cfg.package.model or package.model;
  readyHost =
    if cfg.host == "0.0.0.0" then
      "127.0.0.1"
    else if cfg.host == "::" then
      "[::1]"
    else if lib.hasInfix ":" cfg.host then
      "[${cfg.host}]"
    else
      cfg.host;
in
{
  options.ray.services.hindsight = {
    enable = lib.mkEnableOption "Hindsight memory API";
    package = mkOption {
      type = types.package;
      default = package;
      defaultText = lib.literalExpression "pkgs.callPackage ../../../nix/packages/hindsight.nix {}";
    };
    user = mkOption {
      type = types.strMatching "[a-z_][a-z0-9_-]*";
      default = "hindsight";
    };
    group = mkOption {
      type = types.str;
      default = "hindsight";
    };
    stateDir = mkOption {
      type = types.strMatching "/var/lib/[a-zA-Z0-9_-]+";
      default = "/var/lib/hindsight";
    };
    host = mkOption {
      type = types.str;
      default = "127.0.0.1";
    };
    port = mkOption {
      type = types.port;
      default = 8888;
    };
    openFirewall = lib.mkEnableOption "opening the Hindsight TCP port";
    apiKeyFile = secret "Runtime file with the API key for tenant authentication.";
    llm = {
      provider = mkOption {
        type = types.nullOr types.str;
        default = null;
      };
      model = mkOption {
        type = types.nullOr types.str;
        default = null;
      };
      apiKeyFile = secret "Runtime file with the LLM API key.";
      authFile = secret "Initial Codex auth.json. A restart preserves refreshed tokens.";
    };
    embeddings.provider = mkOption {
      type = types.str;
      default = "onnx";
    };
    reranker.provider = mkOption {
      type = types.str;
      default = "rrf";
    };
    database.createLocally = mkOption {
      type = types.bool;
      default = true;
      description = "Create a local PostgreSQL database with pgvector.";
    };
    settings = mkOption {
      type = types.attrsOf types.str;
      default = { };
      description = "Additional non-secret HINDSIGHT_API_* environment variables.";
    };
  };
  config = mkIf cfg.enable {
    assertions = [
      {
        assertion = lib.all (name: builtins.match "HINDSIGHT_API_[A-Z0-9_]+" name != null) (
          lib.attrNames cfg.settings
        );
        message = "Hindsight settings must use HINDSIGHT_API_* names.";
      }
      {
        assertion =
          cfg.apiKeyFile != null
          || cfg.host == "localhost"
          || cfg.host == "::1"
          || lib.hasPrefix "127." cfg.host;
        message = "ray.services.hindsight.host beyond loopback needs apiKeyFile.";
      }
    ];
    users.groups.${cfg.group} = { };
    users.users.${cfg.user} = {
      isSystemUser = true;
      inherit (cfg) group;
      home = cfg.stateDir;
    };
    networking.firewall.allowedTCPPorts = optional cfg.openFirewall cfg.port;
    services.postgresql = mkIf localDB {
      enable = true;
      extensions = ps: [ ps.pgvector ];
      ensureDatabases = [ cfg.user ];
      ensureUsers = [
        {
          name = cfg.user;
          ensureDBOwnership = true;
        }
      ];
      authentication = lib.mkBefore "local ${cfg.user} ${cfg.user} peer";
    };
    # Only the database administrator can install pgvector.
    systemd.services.postgresql-setup.postStart = mkIf localDB ''
      psql -v ON_ERROR_STOP=1 -d ${cfg.user} -c 'CREATE EXTENSION IF NOT EXISTS vector'
    '';
    systemd.services.hindsight = {
      description = "Hindsight memory API";
      wantedBy = [ "multi-user.target" ];
      after = dbUnits;
      requires = dbUnits;
      # settings go first, so they cannot move the checked host or the database.
      environment =
        cfg.settings
        // {
          HOME = cfg.stateDir;
          HINDSIGHT_API_HOST = cfg.host;
          HINDSIGHT_API_PORT = toString cfg.port;
          HINDSIGHT_API_EMBEDDINGS_PROVIDER = cfg.embeddings.provider;
          HINDSIGHT_API_RERANKER_PROVIDER = cfg.reranker.provider;
        }
        // optionalAttrs (cfg.embeddings.provider == "onnx") {
          HINDSIGHT_API_EMBEDDINGS_ONNX_MODEL_PATH = "${model}/model.onnx";
          HINDSIGHT_API_EMBEDDINGS_ONNX_TOKENIZER_NAME_OR_PATH = toString model;
        }
        // optionalAttrs localDB {
          HINDSIGHT_API_DATABASE_URL = "postgresql://${cfg.user}@/${cfg.user}?host=/run/postgresql&port=${toString config.services.postgresql.settings.port}";
        }
        // optionalAttrs (cfg.llm.provider != null) {
          HINDSIGHT_API_LLM_PROVIDER = cfg.llm.provider;
        }
        // optionalAttrs (cfg.llm.model != null) {
          HINDSIGHT_API_LLM_MODEL = cfg.llm.model;
        }
        // optionalAttrs (cfg.llm.authFile != null) {
          HINDSIGHT_API_LLM_CODEX_HOME = "${cfg.stateDir}/codex";
        }
        // optionalAttrs (cfg.apiKeyFile != null) {
          HINDSIGHT_API_TENANT_EXTENSION = "hindsight_api.extensions.builtin.tenant:ApiKeyTenantExtension";
        };
      serviceConfig = {
        # Started means healthy, so a unit ordered after this one finds the API answering.
        ExecStartPost = pkgs.writeShellScript "hindsight-ready" ''
          for _ in $(seq 300); do
            ${pkgs.curl}/bin/curl -fsg --max-time 5 -o /dev/null "http://${readyHost}:${toString cfg.port}/health" && exit 0
            sleep 1
          done
          exit 1
        '';
        TimeoutStartSec = 330;
        User = cfg.user;
        Group = cfg.group;
        StateDirectory = lib.removePrefix "/var/lib/" cfg.stateDir;
        StateDirectoryMode = "0700";
        WorkingDirectory = cfg.stateDir;
        UMask = "0077";
        Restart = "on-failure";
        RestartSec = 5;
        NoNewPrivileges = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
        PrivateDevices = true;
        ReadWritePaths = [ cfg.stateDir ];
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectKernelLogs = true;
        ProtectControlGroups = true;
        ProtectClock = true;
        ProtectHostname = true;
        RestrictSUIDSGID = true;
        RestrictRealtime = true;
        LockPersonality = true;
        CapabilityBoundingSet = "";
        RestrictAddressFamilies = [
          "AF_UNIX"
          "AF_INET"
          "AF_INET6"
        ];
        LoadCredential =
          optional (cfg.apiKeyFile != null) "tenant:${cfg.apiKeyFile}"
          ++ optional (cfg.llm.apiKeyFile != null) "llm:${cfg.llm.apiKeyFile}"
          ++ optional (cfg.llm.authFile != null) "auth:${cfg.llm.authFile}";
      };
      script = ''
        ${optionalString (cfg.apiKeyFile != null) ''
          export HINDSIGHT_API_TENANT_API_KEY="$(<"$CREDENTIALS_DIRECTORY/tenant")"
          test -n "$HINDSIGHT_API_TENANT_API_KEY"
        ''}
        ${optionalString (cfg.llm.apiKeyFile != null) ''
          export HINDSIGHT_API_LLM_API_KEY="$(<"$CREDENTIALS_DIRECTORY/llm")"
          test -n "$HINDSIGHT_API_LLM_API_KEY"
        ''}
        ${optionalString (cfg.llm.authFile != null) ''
          if [ ! -e codex/auth.json ]; then
            install -Dm600 "$CREDENTIALS_DIRECTORY/auth" codex/auth.json
          fi
        ''}
        exec ${cfg.package}/bin/hindsight-api
      '';
    };
  };
}
