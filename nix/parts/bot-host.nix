{ inputs, ... }:
let
  machine = {
    nixpkgs.hostPlatform = "x86_64-linux";
    boot.loader.grub.enable = false;
    fileSystems."/" = {
      device = "/dev/disk/by-label/nixos";
      fsType = "ext4";
    };
    system.stateVersion = "26.11";
  };

  bots =
    { lib, ... }:
    {
      ray.profiles.botHost = {
        enable = true;
        memory.enable = true;
        browser.enable = true;
      };
      ray.services.hindsight.apiKeyFile = "/run/secrets/hindsight-key";
      ray.services.camoufox.mcp.tokenFile = "/run/secrets/browser-token";
      ray.services.hermes = {
        botDefaults.model.provider = lib.mkDefault "example-provider";
        bots.alpha = {
          model.id = "example-model";
          mcp = [ "camoufox" ];
        };
        bots.beta = {
          model.id = "example-model";
          slack.allowedUsers = [
            "U0000000001"
            "U0000000002"
          ];
          memory.hindsight = false;
          disabledToolsets = [ "terminal" ];
        };
      };
    };

  # Only nixosModules.services: no disko, impermanence, home-manager or ray.user.
  servicesOnly = inputs.nixpkgs.lib.nixosSystem {
    modules = [
      inputs.self.nixosModules.services
      machine
      bots
    ];
  };

  boxHost = inputs.self.lib.mkHost {
    modules = [
      ../../hosts/testhost
      machine
      {
        ray.isolation.boxes.bots = {
          tailscale.enable = false;
          os.nixos.modules = [ bots ];
        };
      }
    ];
  };
in
{
  perSystem =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      hermesPackage = inputs.hermes-agent.packages.${pkgs.stdenv.hostPlatform.system}.default;
      plugin = pkgs.callPackage ../packages/hindsight-hermes.nix {
        python3Packages = hermesPackage.python.pkgs;
      };

      # Forcing drvPath runs every assertion without building the closure.
      evalCheck =
        name: sys: extra:
        pkgs.writeText "ray-${name}" (
          builtins.unsafeDiscardStringContext sys.config.system.build.toplevel.drvPath + extra
        );
    in
    {
      packages.hermes-hindsight-plugin = plugin;

      checks.services-only =
        let
          c = servicesOnly.config;
          h = c.ray.services.hermes;
          expect = {
            "hermes enabled" = h.enable;
            "hindsight enabled" = c.ray.services.hindsight.enable;
            "camoufox enabled" = c.ray.services.camoufox.enable;
            "alpha has memory" = h.bots.alpha.memory.hindsight;
            "beta has no memory" = !h.bots.beta.memory.hindsight;
            "an empty admin list warns" = lib.any (lib.hasInfix "beta.slack.adminUsers is empty") c.warnings;
            "alpha keeps the safe toolsets off" =
              lib.sort lib.lessThan h.bots.alpha.disabledToolsets == [
                "browser"
                "code_execution"
                "computer_use"
                "cronjob"
                "delegation"
                "file"
                "kanban"
                "skills"
                "terminal"
                "vision"
              ];
            "beta keeps its own toolsets" = h.bots.beta.disabledToolsets == [ "terminal" ];
            "hermes points at hindsight" = h.hindsight.url == "http://127.0.0.1:8888";
            "the hindsight key reaches hermes" = h.hindsight.apiKeyFile == "/run/secrets/hindsight-key";
            "the plugin is linked" = map lib.getName h.extraPlugins == [ "hindsight" ];
            "the browser url" = h.mcpServers.camoufox.url == "http://127.0.0.1:8900/mcp";
            "the browser token" =
              h.mcpServers.camoufox.secretFiles == {
                CAMOUFOX_MCP_TOKEN = "/run/secrets/browser-token";
              };
            "the browser header" =
              h.mcpServers.camoufox.headers == {
                Authorization = "Bearer \${CAMOUFOX_MCP_TOKEN}";
              };
            "no ray.user" = !(c ? ray.user);
          };
          wrong = lib.attrNames (lib.filterAttrs (_: ok: !ok) expect);
        in
        assert lib.assertMsg (wrong == [ ]) "services-only: ${lib.concatStringsSep ", " wrong}";
        evalCheck "services-only" servicesOnly "";

      checks.bot-box = evalCheck "bot-box" boxHost "";

      checks.bot-host-driver = config.vmTests.bot-host.driver;

      vmTests.bot-host = pkgs.testers.runNixOSTest {
        name = "ray-bot-host";
        nodes.machine =
          { ... }:
          {
            imports = [ inputs.self.nixosModules.services ];

            systemd.services.test-secrets = {
              wantedBy = [ "multi-user.target" ];
              before = [
                "hermes.service"
                "hindsight.service"
              ];
              requiredBy = [
                "hermes.service"
                "hindsight.service"
              ];
              serviceConfig.Type = "oneshot";
              script = ''
                install -d -m 0700 /run/test-secrets
                # Built at run time, so the store holds only the recipe, never the value.
                printf 'key-%s\n' "$((4000 + 242))" > /run/test-secrets/hindsight-key
                chmod 0400 /run/test-secrets/hindsight-key
              '';
            };

            ray.profiles.botHost = {
              enable = true;
              memory.enable = true;
            };
            ray.services.hindsight = {
              apiKeyFile = "/run/test-secrets/hindsight-key";
              llm.provider = "none";
            };
            ray.services.hermes.bots.alpha = {
              model = {
                provider = "example-provider";
                id = "example-model";
              };
              memory.bank = "alpha-bank";
            };

            virtualisation.memorySize = 4096;
            virtualisation.cores = 2;
          };

        testScript =
          { nodes, ... }:
          let
            python = "${nodes.machine.ray.services.hermes.finalPackage.hermesVenv}/bin/python3";
            probe = pkgs.writeText "probe.py" ''
              import json, os, urllib.request
              from plugins.memory import load_memory_provider

              p = load_memory_provider("hindsight")
              assert p is not None, "no hindsight provider"
              assert p.is_available(), p.unavailable_reason()
              import hindsight_client

              home = os.environ["HERMES_HOME"]
              cfg = json.load(open(f"{home}/hindsight/config.json"))
              env = dict(l.split("=", 1) for l in open(f"{home}/.env").read().split() if "=" in l)
              req = urllib.request.Request(
                  f"{cfg['api_url']}/v1/default/banks",
                  headers={"Authorization": f"Bearer {env['HINDSIGHT_API_KEY']}"},
              )
              urllib.request.urlopen(req, timeout=30).read()
              print("ok")
            '';
          in
          ''
            import json

            h = "/var/lib/hermes/.hermes"
            p = f"{h}/profiles/alpha"

            def running():
                # A crash loop also looks active between restarts, so the main process must stay the same.
                machine.wait_for_unit("hermes.service")
                pid = machine.succeed("systemctl show -P MainPID hermes.service").strip()
                machine.sleep(20)
                assert machine.succeed("systemctl show -P MainPID hermes.service").strip() == pid, "hermes restarted"
                machine.succeed("systemctl is-active hermes.service")
                machine.succeed("test \"$(systemctl show -P NRestarts hermes.service)\" = 0")

            with subtest("hindsight is healthy"):
                machine.wait_for_unit("hindsight.service")
                machine.wait_until_succeeds("curl -fsS http://127.0.0.1:8888/health", timeout=180)

            with subtest("the gateway stays up"):
                running()

            with subtest("the bot points at hindsight with the key"):
                conf = json.loads(machine.succeed(f"cat {p}/config.yaml"))
                assert conf["memory"]["provider"] == "hindsight", conf
                assert "terminal" in conf["agent"]["disabled_toolsets"], conf["agent"]
                hs = json.loads(machine.succeed(f"cat {p}/hindsight/config.json"))
                assert hs == {"mode": "local_external", "api_url": "http://127.0.0.1:8888", "bank_id": "alpha-bank"}, hs
                machine.succeed(f"grep -qx HINDSIGHT_API_KEY=key-4242 {p}/.env")
                machine.succeed(f"test \"$(readlink -f {p}/plugins/hindsight)\" != \"\"")

            with subtest("the Hermes Python loads the plugin and reaches hindsight"):
                out = machine.succeed(
                    f"runuser -u hermes -- env HOME=/var/lib/hermes HERMES_HOME={p} ${python} ${probe}"
                )
                assert out.strip().endswith("ok"), out

            with subtest("no secret is in the Nix store"):
                found = machine.succeed("nix-store -qR /run/current-system | xargs grep -rlsF key-4242 || true")
                assert found.strip() == "", found
          '';
      };
    };
}
