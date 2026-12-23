{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib) mkOption types;
  cfg = config.ray.services.camoufox;

  # import-tree skips paths with a leading _, so the package files are imported here.
  camoufox = pkgs.callPackage ./_camoufox/camoufox.nix { };
  camofox-browser = pkgs.callPackage ./_camoufox/camofox-browser.nix { inherit camoufox; };
  camofox-mcp = pkgs.callPackage ./_camoufox/camofox-mcp.nix { };

  # A path that exists only at run time, so a secret never lands in the Nix store.
  runtimePath =
    types.addCheck (types.strMatching "/[^\n\t]*") (p: !(lib.hasPrefix builtins.storeDir p))
    // {
      description = "absolute path outside the Nix store";
    };

  envValue = types.oneOf [
    types.str
    types.int
    types.bool
  ];
  toEnv = lib.mapAttrs (_: v: if lib.isBool v then lib.boolToString v else toString v);

  isLoopback = host: host == "localhost" || host == "::1" || lib.hasPrefix "127." host;

  display = ":99";
  xTmp = "/run/camoufox/tmp";
  vncPort = 5900;
  serverKey = "${cfg.stateDir}/server-api-key";

  hardening = {
    User = "camoufox";
    Group = "camoufox";
    NoNewPrivileges = true;
    ProtectSystem = "strict";
    ProtectHome = true;
    PrivateTmp = true;
    PrivateDevices = true;
    ProtectKernelTunables = true;
    ProtectKernelModules = true;
    ProtectControlGroups = true;
    RestrictSUIDSGID = true;
    LockPersonality = true;
    UMask = "0077";
    Restart = "on-failure";
    RestartSec = 5;
  };

  # The X units share one /tmp, because the server looks for the Xvfb lock file there.
  xUnit = paths: {
    PrivateTmp = false;
    BindPaths = [ "${xTmp}:/tmp" ];
    ReadWritePaths = [ xTmp ] ++ paths;
  };

  ensureKey = pkgs.writeShellScript "camoufox-server-key" ''
    set -eu
    [ -s ${serverKey} ] || ${pkgs.coreutils}/bin/od -An -tx1 -N32 /dev/urandom \
      | ${pkgs.coreutils}/bin/tr -d ' \n' > ${serverKey}
  '';

  startServer = pkgs.writeShellScript "camoufox-server" ''
    set -eu
    CAMOFOX_API_KEY=$(cat ${serverKey})
    export CAMOFOX_API_KEY
    exec ${lib.getExe cfg.server.package}
  '';

  startMcp = pkgs.writeShellScript "camoufox-mcp" ''
    set -eu
    CAMOFOX_API_KEY=$(cat ${serverKey})
    export CAMOFOX_API_KEY
    ${lib.optionalString (cfg.mcp.tokenFile != null) ''
      CAMOFOX_HTTP_API_KEY=$(cat "$CREDENTIALS_DIRECTORY/token")
      if [ "''${#CAMOFOX_HTTP_API_KEY}" -lt 32 ]; then
        echo "camoufox-mcp: the token needs 32 characters or more" >&2
        exit 1
      fi
      export CAMOFOX_HTTP_API_KEY
    ''}
    exec ${lib.getExe cfg.mcp.package}
  '';

  startViewer = pkgs.writeShellScript "camoufox-viewer" ''
    set -eu
    head -n 1 "$CREDENTIALS_DIRECTORY/password" | grep -q "[^[:space:]]"
    ${pkgs.x11vnc}/bin/x11vnc -display ${display} -localhost -rfbport ${toString vncPort} \
      -forever -shared -noxdamage -passwdfile "$CREDENTIALS_DIRECTORY/password" &
    ${pkgs.python3Packages.websockify}/bin/websockify --web ${pkgs.novnc}/share/webapps/novnc \
      ${cfg.viewer.host}:${toString cfg.viewer.port} 127.0.0.1:${toString vncPort} &
    # Either one ending stops the unit, so systemd restarts both.
    wait -n
    exit 1
  '';
in
{
  options.ray.services.camoufox = {
    enable = lib.mkEnableOption "the Camoufox browser with its REST server and MCP server";

    package = mkOption {
      type = types.package;
      default = camoufox;
      defaultText = lib.literalExpression "rayos camoufox";
      description = "The Camoufox browser. The server reads it from lib/camoufox.";
    };

    stateDir = mkOption {
      type = types.strMatching "/var/lib(/[A-Za-z0-9_][A-Za-z0-9_.-]*)+";
      default = "/var/lib/camoufox";
      description = "Browser profiles, cookies, downloads and the internal server key.";
    };

    openFirewall = mkOption {
      type = types.bool;
      default = false;
      description = "Open the MCP port, and the viewer port when the viewer is on.";
    };

    server = {
      package = mkOption {
        type = types.package;
        default = camofox-browser;
        defaultText = lib.literalExpression "rayos camofox-browser";
        description = "The camofox-browser REST server.";
      };
      port = mkOption {
        type = types.port;
        default = 9377;
        description = "Port of the REST server. It binds 127.0.0.1 and needs a key that only the camoufox user can read.";
      };
      settings = mkOption {
        type = types.attrsOf envValue;
        default = { };
        example = {
          CAMOFOX_MAX_SESSIONS = 10;
        };
        description = "Raw CAMOFOX_* environment values for the REST server.";
      };
    };

    mcp = {
      package = mkOption {
        type = types.package;
        default = camofox-mcp;
        defaultText = lib.literalExpression "rayos camofox-mcp";
        description = "The camofox-mcp server. It runs its streamable HTTP transport at /mcp.";
      };
      host = mkOption {
        type = types.str;
        default = "127.0.0.1";
        description = "Address of the MCP server. Any address but loopback needs tokenFile.";
      };
      port = mkOption {
        type = types.port;
        default = 8900;
        description = "Port of the MCP server.";
      };
      tokenFile = mkOption {
        type = types.nullOr runtimePath;
        default = null;
        example = "/run/secrets/camoufox-mcp-token";
        description = ''
          File with the token that clients send as "Authorization: Bearer <token>".
          The token must have 32 characters or more.
          Null means no token, which only a loopback address allows.
        '';
      };
      settings = mkOption {
        type = types.attrsOf envValue;
        default = { };
        example = {
          CAMOFOX_HTTP_RATE_LIMIT = 120;
        };
        description = "Raw CAMOFOX_* environment values for the MCP server.";
      };
    };

    display.enable = mkOption {
      type = types.bool;
      default = true;
      description = "Run the browser headful on an Xvfb display. Off means headless.";
    };

    viewer = {
      enable = lib.mkEnableOption "a noVNC viewer of the browser display, through x11vnc";
      host = mkOption {
        type = types.str;
        default = "127.0.0.1";
        description = "Address of the noVNC web page.";
      };
      port = mkOption {
        type = types.port;
        default = 6080;
        description = "Port of the noVNC web page.";
      };
      passwordFile = mkOption {
        type = types.nullOr runtimePath;
        default = null;
        description = "File with the VNC password. VNC uses only its first 8 characters.";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    warnings =
      lib.optional (cfg.viewer.enable && !isLoopback cfg.viewer.host)
        "ray.services.camoufox.viewer.host is ${cfg.viewer.host}: VNC passwords use only their first 8 characters, so keep the viewer behind a private network.";
    assertions = [
      {
        assertion = cfg.viewer.enable -> cfg.viewer.passwordFile != null;
        message = "ray.services.camoufox.viewer.enable needs viewer.passwordFile.";
      }
      {
        assertion = cfg.viewer.enable -> cfg.display.enable;
        message = "ray.services.camoufox.viewer.enable needs display.enable.";
      }
      {
        assertion = isLoopback cfg.mcp.host || cfg.mcp.tokenFile != null;
        message = "ray.services.camoufox.mcp.host beyond loopback needs mcp.tokenFile.";
      }
    ];

    users.users.camoufox = {
      isSystemUser = true;
      group = "camoufox";
      home = cfg.stateDir;
    };
    users.groups.camoufox = { };

    systemd.tmpfiles.rules = [
      "d ${cfg.stateDir} 0750 camoufox camoufox -"
    ]
    ++ lib.optionals cfg.display.enable [
      "d /run/camoufox 0750 camoufox camoufox -"
      "d ${xTmp} 0700 camoufox camoufox -"
      "d ${xTmp}/.X11-unix 1777 root root -"
    ];

    networking.firewall.allowedTCPPorts = lib.mkIf cfg.openFirewall (
      [ cfg.mcp.port ] ++ lib.optional cfg.viewer.enable cfg.viewer.port
    );

    systemd.services.camoufox-display = lib.mkIf cfg.display.enable {
      description = "Xvfb display for Camoufox";
      wantedBy = [ "multi-user.target" ];
      serviceConfig =
        hardening
        // xUnit [ ]
        // {
          ExecStart = "${pkgs.xvfb}/bin/Xvfb ${display} -screen 0 1920x1080x24 -nolisten tcp -nolisten local";
        };
    };

    systemd.services.camoufox-server = {
      description = "camofox-browser REST server for Camoufox";
      wantedBy = [ "multi-user.target" ];
      after = [ "network.target" ] ++ lib.optional cfg.display.enable "camoufox-display.service";
      requires = lib.optional cfg.display.enable "camoufox-display.service";
      environment =
        toEnv cfg.server.settings
        // {
          HOME = cfg.stateDir;
          NODE_ENV = "production";
          CAMOFOX_HOST = "127.0.0.1";
          CAMOFOX_PORT = toString cfg.server.port;
          CAMOUFOX_INSTALL_DIR = "${cfg.package}/lib/camoufox";
          PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD = "1";
          CAMOFOX_COOKIES_DIR = "${cfg.stateDir}/cookies";
          CAMOFOX_PROFILES_DIR = "${cfg.stateDir}/profiles";
          CAMOFOX_DOWNLOADS_DIR = "${cfg.stateDir}/downloads";
          CAMOFOX_TRACES_DIR = "${cfg.stateDir}/traces";
          CAMOFOX_HEADLESS = lib.boolToString (!cfg.display.enable);
        }
        // lib.optionalAttrs cfg.display.enable { DISPLAY = display; };
      serviceConfig =
        hardening
        // (if cfg.display.enable then xUnit [ cfg.stateDir ] else { ReadWritePaths = [ cfg.stateDir ]; })
        // {
          ExecStartPre = ensureKey;
          ExecStart = startServer;
          # The server exits with 0 after an idle hour, and nothing else starts it again.
          Restart = "always";
        };
    };

    systemd.services.camoufox-mcp = {
      description = "camofox-mcp server for Camoufox";
      wantedBy = [ "multi-user.target" ];
      after = [ "camoufox-server.service" ];
      requires = [ "camoufox-server.service" ];
      # settings go first, so they cannot move the checked host or drop the token.
      environment = toEnv cfg.mcp.settings // {
        HOME = cfg.stateDir;
        NODE_ENV = "production";
        CAMOFOX_TRANSPORT = "http";
        CAMOFOX_HTTP_HOST = cfg.mcp.host;
        CAMOFOX_HTTP_PORT = toString cfg.mcp.port;
        CAMOFOX_URL = "http://127.0.0.1:${toString cfg.server.port}";
        CAMOFOX_PROFILES_DIR = "${cfg.stateDir}/mcp-profiles";
      };
      serviceConfig = hardening // {
        ExecStart = startMcp;
        # Started means listening, so a unit ordered after this one can connect.
        ExecStartPost = pkgs.writeShellScript "camoufox-mcp-ready" ''
          for _ in $(seq 120); do
            ${pkgs.coreutils}/bin/timeout 5 ${pkgs.bash}/bin/bash -c 'exec 3<>/dev/tcp/${
              if cfg.mcp.host == "0.0.0.0" || cfg.mcp.host == "localhost" then
                "127.0.0.1"
              else if cfg.mcp.host == "::" then
                "::1"
              else
                cfg.mcp.host
            }/${toString cfg.mcp.port}' 2>/dev/null && exit 0
            sleep 1
          done
          exit 1
        '';
        TimeoutStartSec = 150;
        ReadWritePaths = [ cfg.stateDir ];
        LoadCredential = lib.optional (cfg.mcp.tokenFile != null) "token:${cfg.mcp.tokenFile}";
      };
    };

    systemd.services.camoufox-viewer = lib.mkIf cfg.viewer.enable {
      description = "noVNC viewer of the Camoufox display";
      wantedBy = [ "multi-user.target" ];
      after = [ "camoufox-display.service" ];
      requires = [ "camoufox-display.service" ];
      serviceConfig =
        hardening
        // xUnit [ ]
        // {
          ExecStart = startViewer;
          LoadCredential = [ "password:${cfg.viewer.passwordFile}" ];
        };
    };
  };
}
