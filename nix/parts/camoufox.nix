{ inputs, ... }:
{
  perSystem =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      dir = ../../modules/features/services/_camoufox;
      module = ../../modules/features/services/camoufox.nix;
      token = "0123456789abcdef0123456789abcdef";
      machine =
        settings:
        inputs.nixpkgs.lib.nixosSystem {
          modules = [
            module
            {
              nixpkgs.hostPlatform = pkgs.stdenv.hostPlatform.system;
              boot.loader.grub.enable = false;
              fileSystems."/" = {
                device = "none";
                fsType = "tmpfs";
              };
              system.stateVersion = "26.11";
              ray.services.camoufox = {
                enable = true;
              }
              // settings;
            }
          ];
        };
      # The failed assertion messages of a machine with these camoufox settings.
      failures =
        settings: map (a: a.message) (lib.filter (a: !a.assertion) (machine settings).config.assertions);
      # Raw settings may not move a listener off the host that the assertions checked.
      hostsKept =
        let
          s =
            (machine {
              mcp.settings.CAMOFOX_HTTP_HOST = "0.0.0.0";
              server.settings.CAMOFOX_HOST = "0.0.0.0";
            }).config.systemd.services;
        in
        s.camoufox-mcp.environment.CAMOFOX_HTTP_HOST == "127.0.0.1"
        && s.camoufox-server.environment.CAMOFOX_HOST == "127.0.0.1";
      cases = {
        defaults = {
          settings = { };
          want = [ ];
        };
        viewer-without-password = {
          settings.viewer.enable = true;
          want = [ "ray.services.camoufox.viewer.enable needs viewer.passwordFile." ];
        };
        viewer-without-display = {
          settings = {
            viewer = {
              enable = true;
              passwordFile = "/run/secrets/vnc";
            };
            display.enable = false;
          };
          want = [ "ray.services.camoufox.viewer.enable needs display.enable." ];
        };
        open-mcp-without-token = {
          settings.mcp.host = "0.0.0.0";
          want = [ "ray.services.camoufox.mcp.host beyond loopback needs mcp.tokenFile." ];
        };
      };
      wrong = lib.filterAttrs (_: c: failures c.settings != c.want) cases;
    in
    {
      packages = rec {
        camoufox = pkgs.callPackage (dir + "/camoufox.nix") { };
        camofox-browser = pkgs.callPackage (dir + "/camofox-browser.nix") { inherit camoufox; };
        camofox-mcp = pkgs.callPackage (dir + "/camofox-mcp.nix") { };
      };

      checks.camoufox-assertions = pkgs.runCommand "ray-camoufox-assertions" { } (
        if wrong == { } && hostsKept then
          "touch $out"
        else
          ''
            echo "cases with the wrong assertions: ${lib.concatStringsSep ", " (lib.attrNames wrong)}"
            echo "raw settings kept the checked hosts: ${lib.boolToString hostsKept}"
            exit 1
          ''
      );

      # The run needs /dev/kvm, so checks build only the driver: nix build .#vmTests.camoufox
      checks.camoufox-driver = config.vmTests.camoufox.driver;

      vmTests.camoufox = pkgs.testers.runNixOSTest {
        name = "ray-camoufox";
        nodes.machine = {
          # The host modules need a user, so the test takes the service module alone.
          imports = [ module ];
          virtualisation.memorySize = 4096;
          virtualisation.cores = 2;
          environment.etc."camoufox-token" = {
            text = token;
            mode = "0400";
          };
          environment.etc."camoufox-vnc".text = "vncpass1";
          environment.systemPackages = [ pkgs.curl ];
          ray.services.camoufox = {
            enable = true;
            mcp.tokenFile = "/etc/camoufox-token";
          };
          specialisation.viewer.configuration.ray.services.camoufox.viewer = {
            enable = true;
            passwordFile = "/etc/camoufox-vnc";
          };
        };
        testScript = ''
          import json

          def mcp(body, auth=True):
              header = "-H 'Authorization: Bearer ${token}'" if auth else ""
              return machine.succeed(
                  "curl -sS --max-time 120 -X POST http://127.0.0.1:8900/mcp "
                  "-H 'Content-Type: application/json' "
                  "-H 'Accept: application/json, text/event-stream' "
                  f"{header} -d '{json.dumps(body)}' -w '\\n%{{http_code}}'"
              )

          def result(out):
              body, code = out.rsplit("\n", 1)
              assert code == "200", f"HTTP {code}: {body}"
              data = [l[len("data: "):] for l in body.splitlines() if l.startswith("data: ")]
              msg = json.loads(data[-1] if data else body)
              assert "error" not in msg, msg
              return msg["result"]

          def call(name, args):
              res = result(mcp({"jsonrpc": "2.0", "id": 2, "method": "tools/call",
                                "params": {"name": name, "arguments": args}}))
              assert not res.get("isError"), res
              return "".join(c.get("text", "") for c in res["content"])

          machine.wait_for_unit("camoufox-display.service")
          machine.wait_for_unit("camoufox-server.service")
          machine.wait_for_unit("camoufox-mcp.service")
          machine.wait_for_open_port(9377)
          machine.wait_for_open_port(8900)
          machine.fail("systemctl cat camoufox-viewer.service")

          with subtest("the MCP server needs the bearer token"):
              listing = {"jsonrpc": "2.0", "id": 1, "method": "tools/list"}
              assert mcp(listing, auth=False).endswith("401")
              tools = [t["name"] for t in result(mcp(listing))["tools"]]
              assert "create_tab" in tools and "snapshot" in tools, tools

          with subtest("the REST server needs its internal key"):
              code = machine.succeed(
                  "curl -s -o /dev/null -w '%{http_code}' -X POST http://127.0.0.1:9377/tabs "
                  "-H 'Content-Type: application/json' -d '{\"userId\":\"x\"}'"
              )
              assert code == "403", code
              machine.succeed("test $(stat -c %U:%a /var/lib/camoufox/server-api-key) = camoufox:600")

          with subtest("the browser opens a page headful on the Xvfb display"):
              machine.succeed("mkdir -p /srv/page && echo '<title>t</title><p>ray-camoufox-ok</p>' > /srv/page/index.html")
              machine.succeed("systemd-run --unit page -p WorkingDirectory=/srv/page ${pkgs.python3}/bin/python3 -m http.server 8000 --bind 127.0.0.1")
              machine.wait_for_open_port(8000)
              tab = json.loads(call("create_tab", {"url": "http://127.0.0.1:8000/"}))
              tab_id = tab.get("tabId") or tab.get("id")
              assert tab_id, tab
              machine.wait_until_succeeds(
                  f"curl -sS -X POST http://127.0.0.1:8900/mcp -H 'Authorization: Bearer ${token}' "
                  "-H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' "
                  f"""-d '{{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{{"name":"snapshot","arguments":{{"tabId":"{tab_id}"}}}}}}' """
                  "| grep -q ray-camoufox-ok",
                  timeout=120,
              )
              pid = machine.succeed("pgrep -u camoufox -o -f camoufox-bin").strip()
              machine.succeed(f"tr '\\0' '\\n' < /proc/{pid}/environ | grep -qx DISPLAY=:99")
              machine.fail(f"tr '\\0' ' ' < /proc/{pid}/cmdline | grep -q -- -headless")

          with subtest("the viewer serves noVNC and keeps VNC on loopback"):
              machine.succeed("/run/current-system/specialisation/viewer/bin/switch-to-configuration test")
              machine.wait_for_unit("camoufox-viewer.service")
              machine.wait_for_open_port(6080)
              machine.wait_until_succeeds("curl -sf http://127.0.0.1:6080/vnc.html | grep -qi novnc", timeout=60)
              machine.wait_until_succeeds("ss -ltnH 'sport = :5900' | grep -q 127.0.0.1:5900", timeout=60)
              print(machine.succeed("ss -ltnH 'sport = :5900'"))
              machine.fail("ss -ltnH 'sport = :5900' | grep -vE '(127\\.0\\.0\\.1|\\[::1\\]):5900' | grep -q .")
              # The RFB greeting asks for VNC auth (type 2) only.
              machine.succeed(
                  "${pkgs.python3}/bin/python3 -c \"import socket; s=socket.create_connection(('127.0.0.1',5900)); "
                  "v=s.recv(12); s.send(v); n=s.recv(1)[0]; assert list(s.recv(n))==[2]\""
              )
        '';
      };
    };
}
