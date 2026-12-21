{
  config,
  lib,
  pkgs,
  rayInputs,
  ...
}:
let
  cfg = config.ray.services.hermes;
  inherit (lib) mkOption types;
  yaml = pkgs.formats.yaml { };

  home = "${cfg.stateDir}/.hermes";

  # Secrets stay path strings, so the file never gets copied into the store.
  secretPath =
    types.addCheck types.str (s: lib.hasPrefix "/" s && !lib.hasPrefix builtins.storeDir s)
    // {
      description = "absolute path outside the Nix store, as a string";
    };

  # Hermes accepts only these names as profile directories (hermes_constants.py PROFILE_ID_RE).
  profileIdRe = "[a-z0-9][a-z0-9_-]{0,63}";
  reservedNames = [
    "hermes"
    "default"
    "test"
    "tmp"
    "root"
    "sudo"
  ];

  package =
    if cfg.extraPythonPackages == [ ] then
      cfg.package
    else
      cfg.package.override (prev: {
        extraPythonPackages = (prev.extraPythonPackages or [ ]) ++ cfg.extraPythonPackages;
      });

  mcpServerModule = {
    options = {
      url = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "URL of an HTTP MCP server. Set this or `command`.";
      };
      headers = mkOption {
        type = types.attrsOf types.str;
        default = { };
        description = "HTTP headers. Hermes expands `\${VAR}` from the bot's .env, so put a token in `envFile` and refer to it here.";
      };
      command = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "Command of a stdio MCP server. Set this or `url`.";
      };
      args = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "Arguments of `command`.";
      };
      env = mkOption {
        type = types.attrsOf types.str;
        default = { };
        description = "Environment of the stdio server process. Not secret: it is in the Nix store.";
      };
      auth = mkOption {
        type = types.nullOr types.str;
        default = null;
        example = "oauth";
        description = "Auth mode of an HTTP server, such as `oauth`.";
      };
      envFile = mkOption {
        type = types.nullOr secretPath;
        default = null;
        description = "File of `KEY=value` lines added at start to the .env of each bot that uses this server.";
      };
      secretFiles = mkOption {
        type = types.attrsOf secretPath;
        default = { };
        example = {
          TRACKER_TOKEN = "/run/secrets/tracker-token";
        };
        description = "Variables whose value is the whole content of a file, such as a bare token, added at start to the .env of each bot that uses this server.";
      };
      tools.include = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "Only these tools of the server. Empty means all.";
      };
      tools.exclude = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "Tools of the server to hide.";
      };
    };
  };

  botModule =
    { name, ... }:
    {
      options = {
        model.provider = mkOption {
          type = types.nullOr types.str;
          default = null;
          description = "Hermes provider id (`model.provider`).";
        };
        model.id = mkOption {
          type = types.nullOr types.str;
          default = null;
          description = "Model id (`model.default`). Required.";
        };
        soul = mkOption {
          type = types.nullOr (types.either types.path types.str);
          default = null;
          description = "The bot's SOUL.md: a Nix path to a file, or the text itself.";
        };
        toolsets = mkOption {
          type = types.listOf types.str;
          default = [ ];
          description = "Toolsets the bot may use on Slack (`platform_toolsets.slack`).";
        };
        disabledToolsets = mkOption {
          type = types.listOf types.str;
          default = [ ];
          description = "Toolsets off on every surface (`agent.disabled_toolsets`).";
        };
        mcp = mkOption {
          type = types.listOf types.str;
          default = [ ];
          description = "Names from `mcpServers` that this bot gets. Empty means no MCP server.";
        };
        askBefore = mkOption {
          type = types.listOf (types.strMatching "[^.]+\\..+");
          default = [ ];
          example = [ "tracker.create_issue" ];
          description = "`server.tool` calls that need a yes first: the tool costs 2 against a spend limit of 1 for that server. The server's trust stays full.";
        };
        authFile = mkOption {
          type = types.nullOr secretPath;
          default = null;
          description = "Seed of this bot's own auth.json, for a second account. Without it the bot borrows the shared `authFile`. Copied once; Hermes then refreshes its own copy.";
        };
        slack = {
          envFile = mkOption {
            type = types.nullOr secretPath;
            default = null;
            description = "File with `SLACK_BOT_TOKEN` and `SLACK_APP_TOKEN`. Without it the bot has no Slack.";
          };
          allowedUsers = mkOption {
            type = types.listOf types.str;
            default = [ ];
            description = "Slack user ids that may talk to the bot (`SLACK_ALLOWED_USERS`). Empty means nobody.";
          };
          adminUsers = mkOption {
            type = types.listOf types.str;
            default = [ ];
            description = "Slack user ids that may run every slash command. Empty turns the gate off, so every user in `allowedUsers` may run every slash command.";
          };
          requireMention = mkOption {
            type = types.bool;
            default = true;
            description = "Answer in channels only when mentioned.";
          };
          strictMention = mkOption {
            type = types.bool;
            default = true;
            description = "Each thread message needs its own mention.";
          };
          allowBots = mkOption {
            type = types.enum [
              "none"
              "mentions"
              "all"
            ];
            default = "none";
            description = "Messages from other bots that the bot reads.";
          };
          unauthorizedDm = mkOption {
            type = types.enum [
              "ignore"
              "decline"
              "pair"
            ];
            default = "ignore";
            description = "What a DM from a user not in `allowedUsers` gets.";
          };
        };
        memory = {
          hindsight = mkOption {
            type = types.bool;
            default = false;
            description = "Use the Hindsight memory provider at `hindsight.url`. The plugin must be in `extraPlugins`.";
          };
          bank = mkOption {
            type = types.str;
            default = name;
            defaultText = lib.literalMD "the bot name";
            description = "Hindsight memory bank.";
          };
        };
        environment = mkOption {
          type = types.attrsOf types.str;
          default = { };
          description = "Variables in the bot's .env. Not secret: they are in the Nix store.";
        };
        environmentFiles = mkOption {
          type = types.listOf secretPath;
          default = [ ];
          description = "Files of `KEY=value` lines added to the bot's .env at start.";
        };
        settings = mkOption {
          inherit (yaml) type;
          default = { };
          description = "Raw config.yaml of the bot, merged over what rayos renders.";
        };
      };
    };

  bots = lib.attrValues (lib.mapAttrs (name: bot: bot // { inherit name; }) cfg.bots);

  envFilesOf =
    bot:
    lib.optional (bot.slack.envFile != null) bot.slack.envFile
    ++ bot.environmentFiles
    ++ lib.concatMap (
      s:
      lib.optional (
        cfg.mcpServers ? ${s} && cfg.mcpServers.${s}.envFile != null
      ) cfg.mcpServers.${s}.envFile
    ) bot.mcp;

  # A bare secret becomes one `NAME=value` line of a bot's .env.
  secretVar = id: var: ''
    v=$(<"$CREDENTIALS_DIRECTORY/${id}")
    case $v in *$'\n'* | "")
      echo "hermes: the secret for ${var} must be one non-empty line" >&2
      exit 1
      ;;
    esac
    printf '\n%s=%s\n' ${var} "$v"
  '';

  mcpSecretId = s: var: "mcp-${s}-${var}";

  secretVarsOf =
    bot:
    lib.optional (bot.memory.hindsight && cfg.hindsight.apiKeyFile != null) {
      id = "hindsight-key";
      var = "HINDSIGHT_API_KEY";
    }
    ++ lib.concatMap (
      s:
      lib.optionals (cfg.mcpServers ? ${s}) (
        lib.mapAttrsToList (var: _: {
          id = mcpSecretId s var;
          inherit var;
        }) cfg.mcpServers.${s}.secretFiles
      )
    ) bot.mcp;

  credentials = [
    (lib.optional (cfg.authFile != null) "auth:${cfg.authFile}")
    (lib.optional (cfg.hindsight.apiKeyFile != null) "hindsight-key:${cfg.hindsight.apiKeyFile}")
    (lib.mapAttrsToList (
      s: srv: lib.mapAttrsToList (var: f: "${mcpSecretId s var}:${f}") srv.secretFiles
    ) cfg.mcpServers)
  ]
  ++ map (
    bot:
    lib.optional (bot.authFile != null) "${bot.name}-auth:${bot.authFile}"
    ++ lib.imap0 (i: f: "${bot.name}-env-${toString i}:${f}") (envFilesOf bot)
  ) bots;

  mcpEntry =
    bot: n:
    let
      s = cfg.mcpServers.${n};
      gated = map (lib.removePrefix "${n}.") (lib.filter (lib.hasPrefix "${n}.") bot.askBefore);
    in
    lib.filterAttrs (_: v: v != null && v != { } && v != [ ]) {
      inherit (s)
        url
        headers
        command
        args
        env
        auth
        ;
      tools = lib.filterAttrs (_: v: v != [ ]) { inherit (s.tools) include exclude; };
    }
    // lib.optionalAttrs (gated != [ ]) {
      tool_costs = lib.genAttrs gated (_: 2);
      spend_limit = 1;
    };

  botSettings =
    bot:
    lib.recursiveUpdate (
      {
        model = lib.filterAttrs (_: v: v != null) {
          default = bot.model.id;
          inherit (bot.model) provider;
        };
        agent.disabled_toolsets = bot.disabledToolsets;
        # An empty list means no tools and no MCP; "no_mcp" keeps the named toolsets without MCP.
        platform_toolsets.slack =
          bot.toolsets ++ (if bot.mcp == [ ] then lib.optional (bot.toolsets != [ ]) "no_mcp" else bot.mcp);
        mcp_servers = lib.genAttrs bot.mcp (mcpEntry bot);
        auth.adopt_external_logins = false;
        slack = {
          require_mention = bot.slack.requireMention;
          strict_mention = bot.slack.strictMention;
          allow_bots = bot.slack.allowBots;
          unauthorized_dm_behavior = bot.slack.unauthorizedDm;
        }
        // lib.optionalAttrs (bot.slack.adminUsers != [ ]) {
          allow_admin_from = bot.slack.adminUsers;
          group_allow_admin_from = bot.slack.adminUsers;
        };
      }
      // lib.optionalAttrs bot.memory.hindsight { memory.provider = "hindsight"; }
    ) bot.settings;

  rootSettings = lib.recursiveUpdate (
    {
      gateway.multiplex_profiles = true;
      auth.adopt_external_logins = false;
    }
    // lib.optionalAttrs cfg.webapp.enable {
      webapp = {
        enabled = true;
        inherit (cfg.webapp) host port;
      }
      // lib.optionalAttrs (cfg.webapp.publicUrl != "") { public_url = cfg.webapp.publicUrl; };
    }
  ) cfg.settings;
  # The rendered block, because `settings` can override the options.
  webappRendered = rootSettings.webapp or { };
  webappOn = webappRendered.enabled or false;

  # The CLI as the gateway's user sees it, so a login never edits the config that Nix owns.
  loginHermes = pkgs.writeShellScriptBin "hermes" ''
    umask 0077
    export HERMES_HOME=${home} HERMES_MANAGED=true
    exec ${package}/bin/hermes "$@"
  '';

  # Hermes reads an unstamped config.yaml as version 0 on every boot and cannot stamp it itself in managed mode.
  mkConfig =
    name: settings:
    if package ? hermesVenv then
      pkgs.runCommand "hermes-${name}-config.yaml"
        {
          settings = builtins.toJSON settings;
          passAsFile = [ "settings" ];
        }
        ''
          HOME=$TMPDIR ${package.hermesVenv}/bin/python3 - "$settingsPath" > $out <<'PY'
          import json, sys
          from hermes_cli.config_defaults import DEFAULT_CONFIG
          with open(sys.argv[1]) as f:
              settings = json.load(f)
          settings.setdefault("_config_version", DEFAULT_CONFIG["_config_version"])
          json.dump(settings, sys.stdout)
          PY
        ''
    else
      pkgs.writeText "hermes-${name}-config.yaml" (builtins.toJSON settings);

  soulFile =
    bot:
    if builtins.isPath bot.soul || lib.isStorePath bot.soul then
      bot.soul
    else
      pkgs.writeText "hermes-${bot.name}-soul.md" bot.soul;

  envBase =
    bot:
    let
      vars =
        bot.environment
        // lib.optionalAttrs (bot.slack.allowedUsers != [ ]) {
          SLACK_ALLOWED_USERS = lib.concatStringsSep "," bot.slack.allowedUsers;
        };
    in
    pkgs.writeText "hermes-${bot.name}-env" (
      lib.concatStrings (lib.mapAttrsToList (k: v: "${k}=${v}\n") vars)
    );

  hindsightConfig =
    bot:
    pkgs.writeText "hermes-${bot.name}-hindsight.json" (
      builtins.toJSON {
        mode = "local_external";
        api_url = cfg.hindsight.url;
        bank_id = bot.memory.bank;
      }
    );

  # In managed mode Hermes does not make these and stops without them (hermes_cli/config_home.py MANAGED_REQUIRED_SUBDIRS).
  prepareHome = dir: ''
    mkdir -p ${dir}/{cron,sessions,logs,memories,plugins}
    find ${dir}/plugins -maxdepth 1 -type l -lname '${builtins.storeDir}/*' -delete
    ${lib.concatMapStrings (p: ''
      ln -sfn ${p} ${dir}/plugins/${lib.getName p}
    '') cfg.extraPlugins}
  '';

  renderBot =
    bot:
    let
      p = "${home}/profiles/${bot.name}";
    in
    ''
      mkdir -p ${p}
      install -m 0600 ${mkConfig bot.name (botSettings bot)} ${p}/config.yaml
      ${if bot.soul != null then "install -m 0600 ${soulFile bot} ${p}/SOUL.md" else "rm -f ${p}/SOUL.md"}
      {
        cat ${envBase bot}
        ${lib.concatImapStrings (i: _: ''
          printf '\n'
          cat "$CREDENTIALS_DIRECTORY/${bot.name}-env-${toString (i - 1)}"
        '') (envFilesOf bot)}
        ${lib.concatMapStrings (x: secretVar x.id x.var) (secretVarsOf bot)}
      } > ${p}/.env.new
      mv ${p}/.env.new ${p}/.env
      ${lib.optionalString (bot.authFile != null) ''
        [ -e ${p}/auth.json ] || install -m 0600 "$CREDENTIALS_DIRECTORY/${bot.name}-auth" ${p}/auth.json
      ''}
      ${
        if bot.memory.hindsight then
          ''
            mkdir -p ${p}/hindsight
            install -m 0600 ${hindsightConfig bot} ${p}/hindsight/config.json
          ''
        else
          "rm -f ${p}/hindsight/config.json"
      }
      ${prepareHome p}
      rm -f ${p}/gateway.parked
      touch ${p}/.ray-managed
    '';

  # Runs as the service user before the gateway; secrets come in through LoadCredential.
  render = pkgs.writeShellScript "hermes-render" ''
    set -euo pipefail
    shopt -s nullglob
    umask 0077
    mkdir -p ${home}/profiles
    install -m 0600 ${mkConfig "default" rootSettings} ${home}/config.yaml
    ${lib.optionalString (cfg.authFile != null) ''
      [ -e ${home}/auth.json ] || install -m 0600 "$CREDENTIALS_DIRECTORY/auth" ${home}/auth.json
    ''}
    ${prepareHome home}
    ${lib.concatMapStrings renderBot bots}
    # A bot removed from Nix keeps its data but stops being served.
    for d in ${home}/profiles/*/; do
      [ -e "$d.ray-managed" ] || continue
      case " ${lib.concatMapStringsSep " " (b: b.name) bots} " in
        *" $(basename "$d") "*) ;;
        *) touch "$d/gateway.parked" ;;
      esac
    done
  '';
in
{
  options.ray.services.hermes = {
    enable = lib.mkEnableOption "the Hermes agent gateway, one process for every bot";

    package = mkOption {
      type = types.package;
      default = rayInputs.hermes-agent.packages.${pkgs.stdenv.hostPlatform.system}.default;
      defaultText = lib.literalExpression "hermes-agent.packages.\${system}.default";
      description = "The Hermes package.";
    };

    user = mkOption {
      type = types.str;
      default = "hermes";
      description = "User of the gateway. All bots share it.";
    };

    group = mkOption {
      type = types.str;
      default = "hermes";
      description = "Group of the gateway.";
    };

    stateDir = mkOption {
      type = types.strMatching "/var/lib(/[A-Za-z0-9_][A-Za-z0-9_.-]*)+";
      default = "/var/lib/hermes";
      description = "State directory. HERMES_HOME is `.hermes` in it; each bot is `.hermes/profiles/<name>`.";
    };

    authFile = mkOption {
      type = types.nullOr secretPath;
      default = null;
      description = "Seed of the shared auth.json. Bots without their own `authFile` borrow it. Copied once; Hermes then refreshes its own copy.";
    };

    extraPlugins = mkOption {
      type = types.listOf types.package;
      default = [ ];
      description = "Plugin directories linked into each profile's plugins/ under their package name, such as the Hindsight memory plugin.";
    };

    extraPythonPackages = mkOption {
      type = types.listOf types.package;
      default = [ ];
      description = "Python packages added to the Hermes venv, built with `package.python.pkgs`.";
    };

    hindsight.url = mkOption {
      type = types.str;
      default = "http://127.0.0.1:8888";
      description = "Hindsight API URL for bots with `memory.hindsight`.";
    };

    hindsight.apiKeyFile = mkOption {
      type = types.nullOr secretPath;
      default = null;
      description = "File with the bare Hindsight API key. It goes into the .env of each bot with `memory.hindsight` as `HINDSIGHT_API_KEY` at start.";
    };

    finalPackage = mkOption {
      type = types.package;
      readOnly = true;
      default = package;
      defaultText = lib.literalMD "`package` with `extraPythonPackages`";
      description = "The Hermes package that the gateway runs.";
    };

    mcpServers = mkOption {
      type = types.attrsOf (types.submodule mcpServerModule);
      default = { };
      description = "MCP servers that bots may name in `mcp`.";
    };

    botDefaults = mkOption {
      type = types.deferredModule;
      default = { };
      description = "A module merged into every bot. Use `lib.mkDefault` so a bot can change a value.";
    };

    bots = mkOption {
      type = types.attrsOf (
        types.submoduleWith {
          modules = [
            botModule
            cfg.botDefaults
          ];
          shorthandOnlyDefinesConfig = true;
        }
      );
      default = { };
      description = "Bots. Each is a Hermes profile served by the one gateway.";
    };

    settings = mkOption {
      inherit (yaml) type;
      default = { };
      description = "Raw config.yaml of the default profile, merged over what rayos renders.";
    };

    login.enable = mkOption {
      type = types.bool;
      default = false;
      description = "Give the gateway's user a login shell with a `hermes` command on its PATH, so the Hermes Desktop app can attach to the gateway over SSH as that user. Who may log in is the SSH server's choice.";
    };

    webapp = {
      enable = mkOption {
        type = types.bool;
        default = false;
        description = "Serve the Webapp, the Desktop app in a browser, from the gateway.";
      };

      host = mkOption {
        type = types.str;
        default = "127.0.0.1";
        description = "Address the Webapp listens on: a loopback address, a wildcard or one address of this machine, such as its tailnet address. Any address but loopback needs `signInFile`.";
      };

      publicUrl = mkOption {
        type = types.str;
        default = "";
        example = "https://bots.example.ts.net";
        description = "Address that a proxy, such as Tailscale Serve, gives the Webapp at. It turns on the sign-in on a loopback listener too, so it needs `signInFile`.";
      };

      port = mkOption {
        type = types.port;
        default = 9120;
        description = "Port of the Webapp.";
      };

      signInFile = mkOption {
        type = types.nullOr secretPath;
        default = null;
        description = "Environment file with the Webapp sign-in: `HERMES_DASHBOARD_BASIC_AUTH_USERNAME`, `HERMES_DASHBOARD_BASIC_AUTH_PASSWORD_HASH` (scrypt, from `plugins.dashboard_auth.basic.hash_password`) and `HERMES_DASHBOARD_BASIC_AUTH_SECRET` (32 random bytes or more, so a sign-in lasts across restarts).";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    warnings = lib.concatMap (
      b:
      lib.optional (b.slack.adminUsers == [ ] && lib.length b.slack.allowedUsers > 1)
        "ray.services.hermes.bots.${b.name}.slack.adminUsers is empty, so each of its ${toString (lib.length b.slack.allowedUsers)} allowed users may run every slash command."
    ) bots;
    assertions = [
      {
        assertion =
          !webappOn
          || cfg.webapp.signInFile != null
          || (
            (webappRendered.public_url or "") == ""
            && builtins.elem (webappRendered.host or "127.0.0.1") [
              "127.0.0.1"
              "::1"
              "localhost"
            ]
          );
        message = "ray.services.hermes.webapp: a host other than loopback or a publicUrl needs signInFile.";
      }
      {
        assertion = builtins.all (s: (s.url == null) != (s.command == null)) (
          lib.attrValues cfg.mcpServers
        );
        message = "ray.services.hermes.mcpServers: set exactly one of url and command in each server.";
      }
      {
        assertion = lib.all (n: builtins.match "[A-Za-z0-9_-]+" n != null) (
          lib.attrNames (lib.filterAttrs (_: s: s.secretFiles != { }) cfg.mcpServers)
        );
        message = "ray.services.hermes.mcpServers: a server with secretFiles needs a name of letters, digits, dashes and underscores.";
      }
      {
        assertion = lib.all (
          s: lib.all (v: builtins.match "[A-Za-z_][A-Za-z0-9_]*" v != null) (lib.attrNames s.secretFiles)
        ) (lib.attrValues cfg.mcpServers);
        message = "ray.services.hermes.mcpServers.*.secretFiles: each name must be an environment variable name.";
      }
    ]
    ++ lib.concatMap (bot: [
      {
        assertion = builtins.match profileIdRe bot.name != null && !builtins.elem bot.name reservedNames;
        message = "ray.services.hermes.bots.${bot.name}: Hermes needs a lowercase profile name (${profileIdRe}) that is not one of ${toString reservedNames}.";
      }
      {
        assertion = bot.model.id != null;
        message = "ray.services.hermes.bots.${bot.name}.model.id is not set.";
      }
      {
        assertion = builtins.all (s: cfg.mcpServers ? ${s}) bot.mcp;
        message = "ray.services.hermes.bots.${bot.name}.mcp names a server that is not in mcpServers.";
      }
      {
        assertion = builtins.all (
          a: builtins.elem (lib.head (lib.splitString "." a)) bot.mcp
        ) bot.askBefore;
        message = "ray.services.hermes.bots.${bot.name}.askBefore names a server that is not in the bot's mcp.";
      }
    ]) bots;

    users.users.${cfg.user} = {
      isSystemUser = true;
      inherit (cfg) group;
      home = cfg.stateDir;
    }
    // lib.optionalAttrs cfg.login.enable {
      shell = pkgs.bashInteractive;
      # Desktop runs its install check with the remote's python3 before it attaches.
      packages = [
        loginHermes
        pkgs.python3
      ];
    };
    users.groups.${cfg.group} = { };

    systemd.tmpfiles.rules = [ "d ${cfg.stateDir} 0750 ${cfg.user} ${cfg.group} - -" ];

    systemd.services.hermes = {
      description = "Hermes agent gateway";
      wantedBy = [ "multi-user.target" ];
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];
      environment = {
        HOME = cfg.stateDir;
        HERMES_HOME = home;
        # Hermes then refuses to change the config that Nix owns.
        HERMES_MANAGED = "true";
      };
      path = [
        package
        pkgs.bash
        pkgs.coreutils
        pkgs.findutils
        pkgs.git
      ];
      serviceConfig = {
        User = cfg.user;
        Group = cfg.group;
        WorkingDirectory = cfg.stateDir;
        ExecStartPre = render;
        ExecStart = "${package}/bin/hermes gateway run";
        LoadCredential = lib.flatten credentials;
        EnvironmentFile = lib.optional (webappOn && cfg.webapp.signInFile != null) cfg.webapp.signInFile;
        Restart = "always";
        RestartSec = 5;
        UMask = "0077";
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
      };
    };
  };
}
