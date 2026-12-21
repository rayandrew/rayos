# Two Hermes bots on one gateway. Slack is not reachable, so the test checks the unit and the files it renders.
{ inputs, ... }:
{
  perSystem =
    { config, pkgs, ... }:
    {
      checks.hermes-driver = config.vmTests.hermes.driver;

      vmTests.hermes = pkgs.testers.runNixOSTest {
        name = "ray-hermes";
        nodes.machine =
          { lib, ... }:
          {
            imports = [ ../../modules/features/services/hermes.nix ];
            _module.args.rayInputs = inputs;

            # The secrets exist only at run time, as they do with sops.
            systemd.services.test-secrets = {
              wantedBy = [ "multi-user.target" ];
              before = [ "hermes.service" ];
              requiredBy = [ "hermes.service" ];
              serviceConfig.Type = "oneshot";
              script = ''
                install -d -m 0700 /run/test-secrets
                cd /run/test-secrets
                # Built at run time, so the store holds only the recipe, never the value.
                m="S3CR3T-$((4000 + 242))"
                printf '{"seed": "shared-%s"}' "$m" > shared-auth
                printf '{"seed": "alpha-%s"}' "$m" > alpha-auth
                printf 'SLACK_BOT_TOKEN=xoxb-alpha-%s\nSLACK_APP_TOKEN=xapp-alpha-%s\n' "$m" "$m" > alpha-slack
                printf 'TRACKER_TOKEN=tracker-%s\n' "$m" > tracker
                printf 'key-%s\n' "$m" > tracker-key
                printf 'BETA_KEY=beta-%s\n' "$m" > beta-env
                # The same scrypt hash that hash_password prints.
                h=$(${pkgs.python3}/bin/python3 -c 'import base64, hashlib, os, sys
                s = os.urandom(16)
                d = hashlib.scrypt(sys.argv[1].encode(), salt=s, n=16384, r=8, p=1, dklen=32)
                print("scrypt$16384$8$1$" + base64.b64encode(s).decode() + "$" + base64.b64encode(d).decode())' "pw-$m")
                printf 'HERMES_DASHBOARD_BASIC_AUTH_USERNAME=owner\nHERMES_DASHBOARD_BASIC_AUTH_PASSWORD_HASH=%s\nHERMES_DASHBOARD_BASIC_AUTH_SECRET=%s\n' \
                  "$h" "$(head -c 48 /dev/urandom | base64 | tr -d '\n/+=')" > webapp
                chmod 0400 *
              '';
            };

            ray.services.hermes = {
              enable = true;
              authFile = "/run/test-secrets/shared-auth";
              mcpServers = {
                tracker = {
                  url = "http://127.0.0.1:9/mcp";
                  headers.Authorization = "Bearer \${TRACKER_TOKEN}";
                  envFile = "/run/test-secrets/tracker";
                  secretFiles.TRACKER_KEY = "/run/test-secrets/tracker-key";
                };
                files.command = "false";
              };
              botDefaults = {
                model.provider = lib.mkDefault "example-provider";
                disabledToolsets = lib.mkDefault [ "terminal" ];
              };
              bots.alpha = {
                model.id = "example-model";
                soul = "You are alpha.";
                toolsets = [
                  "web"
                  "memory"
                ];
                mcp = [ "tracker" ];
                askBefore = [ "tracker.create_issue" ];
                authFile = "/run/test-secrets/alpha-auth";
                slack = {
                  envFile = "/run/test-secrets/alpha-slack";
                  allowedUsers = [ "U0EXAMPLE1" ];
                  adminUsers = [ "U0EXAMPLE1" ];
                };
                memory.hindsight = true;
              };
              bots.beta = {
                model.id = "example-model";
                soul = pkgs.writeText "beta-soul.md" "You are beta.";
                toolsets = [ "memory" ];
                disabledToolsets = [
                  "terminal"
                  "file"
                ];
                environmentFiles = [ "/run/test-secrets/beta-env" ];
              };
              login.enable = true;
              webapp = {
                enable = true;
                publicUrl = "https://bots.example.test";
                signInFile = "/run/test-secrets/webapp";
              };
            };

            environment.systemPackages = [ pkgs.curl ];
            virtualisation.memorySize = 2048;
            system.stateVersion = "26.11";
          };

        testScript = ''
          import json

          h = "/var/lib/hermes/.hermes"
          m = "S3CR3T-4242"

          def conf(bot):
              return json.loads(machine.succeed(f"cat {h}/profiles/{bot}/config.yaml"))

          def running():
              # A crash loop also looks active between restarts, so the main process must stay the same.
              machine.wait_for_unit("hermes.service")
              pid = machine.succeed("systemctl show -P MainPID hermes.service").strip()
              machine.sleep(20)
              assert machine.succeed("systemctl show -P MainPID hermes.service").strip() == pid, "hermes restarted"
              machine.succeed("systemctl is-active hermes.service")
              machine.succeed("test \"$(systemctl show -P NRestarts hermes.service)\" = 0")

          running()
          machine.succeed(f"test \"$(stat -c %U {h}/profiles/alpha/.env)\" = hermes")
          machine.succeed(f"test \"$(stat -c %a {h}/profiles/alpha/.env)\" = 600")

          with subtest("the default profile runs the multiplexer"):
              root = json.loads(machine.succeed(f"cat {h}/config.yaml"))
              assert root["gateway"]["multiplex_profiles"] is True, root
              assert root["auth"]["adopt_external_logins"] is False, root
              assert "mcp_servers" not in root, root

          with subtest("the gateway listens only on loopback"):
              uid = machine.succeed("id -u hermes").strip()
              mine = [l.split() for l in machine.succeed("ss -Hltune").splitlines() if f" uid:{uid} " in l]
              print("hermes listeners:", mine)
              assert mine, "no hermes listener found"
              for cols in mine:
                  assert cols[4].startswith(("127.", "[::1]:")), cols

          with subtest("the gateway serves the Webapp with the sign-in from the file"):
              assert root["webapp"] == {"enabled": True, "host": "127.0.0.1", "port": 9120, "public_url": "https://bots.example.test"}, root["webapp"]
              machine.wait_until_succeeds("curl -sf -o /dev/null http://127.0.0.1:9120/", timeout=120)
              # As Tailscale Serve sends it: the public host, and no session, so the API is shut.
              code = machine.succeed("curl -s -o /dev/null -w '%{http_code}' -H 'Host: bots.example.test' -H 'X-Forwarded-Proto: https' http://127.0.0.1:9120/api/config").strip()
              assert code in ("401", "403"), code
              def sign_in(password):
                  body = json.dumps({"provider": "basic", "username": "owner", "password": password})
                  return machine.succeed(
                      "curl -s -D /tmp/headers -o /dev/null -w '%{http_code}' -H 'Host: bots.example.test' -H 'X-Forwarded-Proto: https'"
                      " -H 'Origin: https://bots.example.test' -H 'Content-Type: application/json'"
                      f" --data '{body}' http://127.0.0.1:9120/auth/password-login"
                  ).strip()
              assert sign_in("wrong") == "401", "a wrong password signed in"
              assert sign_in(f"pw-S3CR3T-{4000 + 242}") == "200", "the right password did not sign in"
              # The cookies go back by hand, because curl keeps Secure cookies off plain http.
              cookies = machine.succeed("sed -n 's/^[Ss]et-[Cc]ookie: \\([^;]*\\).*/\\1/p' /tmp/headers | paste -sd ';'").strip()
              assert cookies, "the sign-in set no cookie"
              code = machine.succeed(
                  "curl -s -o /dev/null -w '%{http_code}' -H 'Host: bots.example.test' -H 'X-Forwarded-Proto: https'"
                  f" -H 'Cookie: {cookies}' http://127.0.0.1:9120/api/config"
              ).strip()
              assert code == "200", f"a signed-in API call got {code}"
              pid = machine.succeed("systemctl show -P MainPID hermes.service").strip()
              machine.succeed(f"tr '\\0' '\\n' < /proc/{pid}/environ | grep -qx HERMES_DASHBOARD_BASIC_AUTH_USERNAME=owner")

          with subtest("a login as the gateway's user reaches the gateway, as Desktop does over SSH"):
              assert machine.succeed("getent passwd hermes").strip().endswith("/bin/bash"), "no login shell"
              probe = json.loads(machine.succeed("su - hermes -c 'hermes gateway tickets --probe --json'"))
              print("tickets probe:", probe)
              assert probe.get("protocol") == 1, probe
              # Desktop's install check runs `python3 -` in a shell that is not a login shell.
              machine.succeed("su hermes -s /bin/sh -c 'PATH=/etc/profiles/per-user/hermes/bin python3 -c pass'")
              # Nix owns the config, so the login's CLI must refuse to change it.
              out = machine.succeed("su - hermes -c 'hermes config set model.default other' 2>&1")
              assert "managed by nixos" in out, out

          with subtest("each bot holds only its MCP servers"):
              a, b = conf("alpha"), conf("beta")
              assert list(a["mcp_servers"]) == ["tracker"], a["mcp_servers"]
              assert a["platform_toolsets"]["slack"] == ["web", "memory", "tracker"], a["platform_toolsets"]
              assert b["mcp_servers"] == {}, b["mcp_servers"]
              assert b["platform_toolsets"]["slack"] == ["memory", "no_mcp"], b["platform_toolsets"]

          with subtest("askBefore sets a cost and a limit, trust stays full"):
              t = conf("alpha")["mcp_servers"]["tracker"]
              assert t["tool_costs"] == {"create_issue": 2}, t
              assert t["spend_limit"] == 1, t
              assert "trust" not in t, t
              assert t["headers"]["Authorization"] == "Bearer ''${TRACKER_TOKEN}", t

          with subtest("bot settings and defaults"):
              a, b = conf("alpha"), conf("beta")
              assert a["model"] == {"default": "example-model", "provider": "example-provider"}, a["model"]
              assert a["agent"]["disabled_toolsets"] == ["terminal"], a["agent"]
              assert b["agent"]["disabled_toolsets"] == ["terminal", "file"], b["agent"]
              assert a["auth"]["adopt_external_logins"] is False
              assert a["slack"]["require_mention"] is True and a["slack"]["strict_mention"] is True, a["slack"]
              assert a["slack"]["allow_bots"] == "none", a["slack"]
              assert a["slack"]["unauthorized_dm_behavior"] == "ignore", a["slack"]
              assert a["slack"]["allow_admin_from"] == ["U0EXAMPLE1"], a["slack"]
              assert a["memory"]["provider"] == "hindsight", a
              assert "_config_version" in a, a
              hs = json.loads(machine.succeed(f"cat {h}/profiles/alpha/hindsight/config.json"))
              assert hs == {"mode": "local_external", "api_url": "http://127.0.0.1:8888", "bank_id": "alpha"}, hs
              machine.fail(f"test -e {h}/profiles/beta/hindsight")
              machine.succeed(f"grep -qx 'You are alpha.' {h}/profiles/alpha/SOUL.md")
              machine.succeed(f"grep -qx 'You are beta.' {h}/profiles/beta/SOUL.md")

          with subtest("each .env holds only its bot's secrets"):
              machine.succeed(f"grep -qx SLACK_BOT_TOKEN=xoxb-alpha-{m} {h}/profiles/alpha/.env")
              machine.succeed(f"grep -qx TRACKER_TOKEN=tracker-{m} {h}/profiles/alpha/.env")
              machine.succeed(f"grep -qx TRACKER_KEY=key-{m} {h}/profiles/alpha/.env")
              machine.succeed(f"grep -qx SLACK_ALLOWED_USERS=U0EXAMPLE1 {h}/profiles/alpha/.env")
              machine.succeed(f"grep -qx BETA_KEY=beta-{m} {h}/profiles/beta/.env")
              machine.fail(f"grep -q alpha-{m} {h}/profiles/beta/.env")
              machine.fail(f"grep -q tracker-{m} {h}/profiles/beta/.env")
              machine.fail(f"grep -q key-{m} {h}/profiles/beta/.env")

          with subtest("auth seeds: copied once, never over a refreshed token"):
              machine.succeed(f"grep -q shared-{m} {h}/auth.json")
              machine.succeed(f"grep -q alpha-{m} {h}/profiles/alpha/auth.json")
              machine.fail(f"test -e {h}/profiles/beta/auth.json")
              machine.succeed(f"echo refreshed > {h}/auth.json")
              machine.succeed(f"echo refreshed > {h}/profiles/alpha/auth.json")
              machine.succeed("systemctl restart hermes.service")
              running()
              machine.succeed(f"grep -qx refreshed {h}/auth.json")
              machine.succeed(f"grep -qx refreshed {h}/profiles/alpha/auth.json")

          with subtest("a bot gone from Nix is parked, not deleted"):
              machine.succeed(f"mkdir {h}/profiles/old && touch {h}/profiles/old/.ray-managed {h}/profiles/old/config.yaml")
              machine.succeed(f"chown -R hermes:hermes {h}/profiles/old")
              machine.succeed("systemctl restart hermes.service")
              running()
              machine.succeed(f"test -e {h}/profiles/old/gateway.parked")
              machine.fail(f"test -e {h}/profiles/alpha/gateway.parked")

          with subtest("no secret is in the Nix store"):
              found = machine.succeed(f"nix-store -qR /run/current-system | xargs grep -rlsF {m} || true")
              assert found.strip() == "", found
              machine.succeed(f"grep -rqF {m} {h}")
        '';
      };
    };
}
