_: {
  perSystem = { config, pkgs, ... }: {
    packages.hindsight-api = pkgs.callPackage ../packages/hindsight.nix { };
    checks.hindsight-driver = config.vmTests.hindsight.driver;
    vmTests.hindsight = pkgs.testers.runNixOSTest {
      name = "hindsight";
      nodes.machine = {
        imports = [ ../../modules/features/services/hindsight.nix ];
        ray.services.hindsight = {
          enable = true;
          apiKeyFile = "/run/tenant-key";
          llm = {
            provider = "none";
            authFile = "/run/auth-seed";
          };
        };
        systemd.tmpfiles.rules = [
          "f /run/tenant-key 0600 root root - test-key"
          "f /run/auth-seed 0600 root root - seed"
        ];
        virtualisation.memorySize = 4096;
        virtualisation.cores = 2;
      };
      testScript = ''
        machine.wait_for_unit("hindsight.service")
        health = "curl -fsS http://127.0.0.1:8888/health"
        machine.wait_until_succeeds(health, timeout=180)
        machine.succeed("runuser -u hindsight -- psql -Atc 'SELECT extname FROM pg_extension' | grep -x vector")
        banks = "http://127.0.0.1:8888/v1/default/banks"
        machine.fail(f"curl -fsS {banks}")
        machine.succeed(f"curl -fsS -H 'Authorization: Bearer test-key' {banks}")
        auth = "/var/lib/hindsight/codex/auth.json"
        machine.succeed(f"grep -x seed {auth}")
        machine.succeed(f"echo refreshed > {auth}")
        machine.succeed("systemctl restart hindsight.service")
        machine.wait_until_succeeds(health, timeout=180)
        machine.succeed(f"grep -x refreshed {auth}")
      '';
    };
  };
}
