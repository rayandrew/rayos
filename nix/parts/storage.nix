{ inputs, ... }:
let
  testhostModule = ../../hosts/testhost;

  # Test-only secrets. disko's test helper writes these two key files in the installer.
  privatePassphrase = "secretsecret";
  userPassword = "additionalSecret";
  newPassword = "changedSecret1";
  newerPassword = "changedSecret2";
  lastPassword = "changedSecret3";
  hashFile = "/persist/etc/ray/tester.hash";

  # Each test disk is 4 GiB, so the special vdev is small.
  fullDisks = {
    dataDisk = "/dev/vdc";
    boxDisk = "/dev/vdd";
    boxSpecialSize = "256M";
  };
  oneDisk = {
    dataDisk = null;
  };
  # Shaped as a laptop with a second disk and no box disk.
  dataOnly = {
    dataDisk = "/dev/vdc";
  };
  boxNoSpecial = {
    dataDisk = null;
    boxDisk = "/dev/vdc";
  };

  storageModule = extraDisks: {
    nixpkgs.hostPlatform = "x86_64-linux";
    ray.storage = {
      disks = extraDisks // {
        enable = true;
        systemDisk = "/dev/vdb";
        privateKeyFile = "/tmp/secret.key";
        homeKeyFile = "/tmp/additionalSecret.key";
      };
      impermanence.enable = true;
      unlock.enable = true;
    };
    users.users.tester.hashedPasswordFile = hashFile;
  };

  mkStorageHost =
    extraDisks:
    inputs.self.lib.mkHost {
      modules = [
        testhostModule
        (storageModule extraDisks)
      ];
    };
  storagehost = mkStorageHost fullDisks;
  storagehostOneDisk = mkStorageHost oneDisk;
  storagehostDataOnly = mkStorageHost dataOnly;
  storagehostBoxNoSpecial = mkStorageHost boxNoSpecial;
in
{
  flake.nixosConfigurations.storagehost = storagehost;

  perSystem =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      expectCheck =
        name: expect:
        let
          wrong = lib.filterAttrs (_: ok: !ok) expect;
        in
        pkgs.runCommand name { } (
          if wrong == { } then
            "touch $out"
          else
            ''
              echo "failed: ${lib.concatStringsSep ", " (lib.attrNames wrong)}"
              exit 1
            ''
        );

      c = storagehost.config;
      one = storagehostOneDisk.config;
      dataOnlyCfg = storagehostDataOnly.config;
      boxNoSpecialCfg = storagehostBoxNoSpecial.config;
      incusUnits = [
        c.systemd.services.incus
        c.systemd.services.incus-startup
        c.systemd.services.incus-preseed
        c.systemd.sockets.incus
        c.systemd.sockets.incus-user
      ];
    in
    {
      checks.storagehost = c.system.build.toplevel;
      checks.storagehost-one-disk = one.system.build.toplevel;
      checks.storagehost-data-only = dataOnlyCfg.system.build.toplevel;
      checks.storagehost-box-no-special = boxNoSpecialCfg.system.build.toplevel;

      checks.storage = expectCheck "ray-storage" {
        "root is the rolled back dataset" = c.fileSystems."/".device == "rpool/local/root";
        "persist is needed for boot" = c.fileSystems."/persist".neededForBoot;
        "home of the user is not mounted at boot" = !(c.fileSystems ? "/home/tester");
        "incus data is not mounted at boot" = !(c.fileSystems ? "/var/lib/incus");
        "shared folder is not mounted at boot" = !(c.fileSystems ? "/srv/shared");
        "boot never asks for a key" = !c.boot.zfs.requestEncryptionCredentials;
        "only password logins open the home" =
          lib.attrNames (lib.filterAttrs (_: s: s.zfs) c.security.pam.services) == [
            "greetd"
            "login"
          ];
        "plain passwd sends only the ray user to ray-passwd" =
          c.security.pam.services.passwd.rules.password.ray-passwd-deny.enable
          &&
            c.security.pam.services.passwd.rules.password.ray-other-user.args == [
              "quiet"
              "user"
              "!="
              "tester"
            ];
        "root rolls back before it mounts" =
          lib.elem "sysroot.mount" c.boot.initrd.systemd.services.ray-rollback-root.before;
        "locked home is closed at boot" =
          c.systemd.services.ray-close-home.wantedBy == [ "multi-user.target" ];
        "machine id is kept" = lib.elem "/etc/machine-id" (
          map (f: f.filePath) c.environment.persistence."/persist".files
        );
        "every incus unit waits for the unlock" = lib.all (
          u: u.wantedBy == [ "ray-unlocked.target" ]
        ) incusUnits;
        "one-disk host has no data pool" = !(one.disko.devices.zpool ? dpool);
        "one-disk host has no shared folder" = !(one.fileSystems ? "/srv/shared");
        "one-disk host has no box pool" = !(one.disko.devices.zpool ? boxpool);
        "one-disk host keeps the boxes in a dir pool" =
          (lib.head one.virtualisation.incus.preseed.storage_pools).driver == "dir";
        "boxes live on the box pool" =
          lib.head c.virtualisation.incus.preseed.storage_pools == {
            name = "default";
            driver = "zfs";
            config.source = "boxpool/private/incus";
          };
        "box pool puts small blocks on the system disk" =
          c.disko.devices.zpool.boxpool.mode.topology.special == [
            {
              mode = "";
              members = [ "/dev/disk/by-partlabel/disk-system-special" ];
            }
          ]
          && c.disko.devices.disk.system.content.partitions.special.size == "256M";
        "the pools trim each week" = c.services.zfs.trim.enable;
        "data-only host keeps the boxes in a dir pool" =
          (lib.head dataOnlyCfg.virtualisation.incus.preseed.storage_pools).driver == "dir";
        "data-only host has no box pool" = !(dataOnlyCfg.disko.devices.zpool ? boxpool);
        "box pool without a special vdev uses only its disk" =
          boxNoSpecialCfg.disko.devices.zpool.boxpool.mode == ""
          && !(boxNoSpecialCfg.disko.devices.disk.system.content.partitions ? special)
          && !(boxNoSpecialCfg.disko.devices.zpool.boxpool.rootFsOptions ? special_small_blocks);
      };

      checks.install-driver = config.vmTests.install.driver;

      vmTests.install =
        let
          diskoLib = pkgs.callPackage "${inputs.disko}/lib" {
            makeTest = import "${pkgs.path}/nixos/tests/make-test-python.nix";
            eval-config = import "${pkgs.path}/nixos/lib/eval-config.nix";
            qemu-common = import "${pkgs.path}/nixos/lib/qemu-common.nix";
          };
        in
        diskoLib.testLib.makeDiskoTest {
          inherit pkgs;
          name = "ray-install";
          disko-config = {
            networking.hostId = c.networking.hostId;
            disko.devices = import ../../modules/features/storage/_layout.nix (
              fullDisks
              // {
                inherit lib;
                user = "tester";
                systemDisk = "/dev/vdb";
                privateKeyFile = "/tmp/secret.key";
                homeKeyFile = "/tmp/additionalSecret.key";
              }
            );
          };
          extraInstallerConfig = {
            networking.hostId = c.networking.hostId;
            environment.systemPackages = [
              config.packages.ray-install
              pkgs.mkpasswd
            ];
          };
          inherit (storagehost) extendModules;
          # disko's helper mounts the store over 9p, where the Nix daemon cannot chown it.
          # A writable layer on top, as in a normal NixOS test, lets home-manager use the daemon.
          extraSystemConfig = {
            fileSystems = {
              "/nix/.ro-store" = {
                device = "nix-store";
                fsType = "9p";
                neededForBoot = true;
                options = [
                  "trans=virtio"
                  "version=9p2000.L"
                  "cache=loose"
                ];
              };
              "/nix/.rw-store" = {
                fsType = "tmpfs";
                options = [ "mode=0755" ];
                neededForBoot = true;
              };
              "/nix/store" = lib.mkOverride 40 {
                fsType = "overlay";
                device = "overlay";
                neededForBoot = true;
                overlay = {
                  lowerdir = [ "/nix/.ro-store" ];
                  upperdir = "/nix/.rw-store/upper";
                  workdir = "/nix/.rw-store/work";
                };
              };
            };
          };
          # The last time disko loads keys from the files is before this point.
          postDisko = ''
            machine.succeed("ray-install finish tester 1000")
            for ds in ["rpool/private", "dpool/private", "boxpool/private", "rpool/safe/home/tester"]:
                machine.succeed(f"test $(zfs get -H -o value keylocation {ds}) = prompt")
            machine.succeed("test $(stat -c %u:%g:%a /mnt/home/tester) = 1000:100:700")
            machine.succeed("mkdir -p /mnt${dirOf hashFile} && echo ${userPassword} | mkpasswd -m yescrypt -s > /mnt${hashFile} && chmod 600 /mnt${hashFile}")
          '';
          extraTestScript = ''
            machine.wait_for_unit("multi-user.target")
            machine_id = machine.succeed("cat /etc/machine-id").strip()
            machine.succeed("touch /ephemeral-check")
            machine.succeed("mkdir -p /persist/keep && touch /persist/keep/file")

            for path in ["/var/lib/incus", "/srv/shared", "/home/tester"]:
                machine.fail(f"mountpoint -q {path}")
            for unit in ["incus.service", "incus-startup.service", "incus-preseed.service", "incus.socket", "incus-user.socket"]:
                machine.fail(f"systemctl is-active --quiet {unit}")

            # shutdown and start wait for each step, so the old shell cannot answer.
            machine.shutdown()
            machine.start()
            machine.wait_for_unit("multi-user.target")
            machine.fail("test -e /ephemeral-check")
            machine.succeed("test -e /persist/keep/file")
            assert machine.succeed("cat /etc/machine-id").strip() == machine_id, "machine id changed"

            machine.succeed("echo ${privatePassphrase} | ray-unlock")
            machine.succeed("mountpoint -q /var/lib/incus")
            machine.succeed("mountpoint -q /srv/shared")
            machine.wait_for_unit("incus-preseed.service")
            machine.succeed("incus network show incusbr0")
            machine.succeed("echo ${privatePassphrase} | ray-unlock")

            with subtest("the boxes live on the box pool, with small blocks on the system disk"):
                machine.succeed("test $(zfs get -H -o value keystatus boxpool/private) = available")
                vdevs = machine.succeed("zpool list -v -H -P boxpool").splitlines()
                at = [n for n, line in enumerate(vdevs) if line.split()[:1] == ["special"]]
                assert at, "\n".join(vdevs)
                special = vdevs[at[0] + 1].split()[0]
                disk = machine.succeed(f"lsblk -no PKNAME $(readlink -f {special})").strip()
                # The booted VM names its disks in another order than the installer.
                system = machine.succeed("lsblk -no PKNAME $(findmnt -no SOURCE /boot)").strip()
                assert disk == system, f"special vdev {special} is on {disk}, not the system disk {system}"
                machine.succeed("test $(zfs get -H -o value recordsize boxpool) = 1M")
                machine.succeed("test $(zfs get -H -o value special_small_blocks boxpool) = 64K")
                machine.succeed("test \"$(incus storage get default source)\" = boxpool/private/incus")
                machine.succeed("incus storage show default | grep -qx 'driver: zfs'")

            # disko's helper registers the store paths only in the installer, which nixos-install would copy.
            machine.succeed("nix-store --load-db < ${
              pkgs.closureInfo { rootPaths = [ c.home-manager.users.tester.home.activationPackage ]; }
            }/registration")
            machine.fail("mountpoint -q /home/tester")
            # A session without the password must not write into the closed mount point.
            machine.fail("runuser -u tester -- touch /home/tester/leak", timeout=30)
            # An open session without the password, such as SSH, starts the user manager first.
            machine.succeed("systemctl start user@1000.service")
            machine.fail("systemctl is-active home-manager-tester.service")
            machine.send_key("alt-f2")
            machine.wait_until_tty_matches("2", "login: ")
            machine.send_chars("tester\n")
            machine.wait_until_tty_matches("2", "Password: ")
            machine.send_chars("${userPassword}\n")
            try:
                machine.wait_until_succeeds("mountpoint -q /home/tester", timeout=60)
            except Exception:
                print(machine.execute("ls -ld /home/tester; ls -la /run/pam_zfs_key* /var/run/pam_zfs_key* 2>&1; for f in /run/pam_zfs_key*/*; do echo $f; cat $f; done; zfs get -H keystatus,mounted,canmount,mountpoint rpool/safe/home/tester")[1])
                raise
            try:
                machine.wait_until_succeeds("systemctl is-active home-manager-tester.service", timeout=180)
                machine.succeed("test -e /home/tester/.config/sway/config")
            except Exception:
                print(machine.execute("su tester -s /bin/sh -c 'XDG_RUNTIME_DIR=/run/user/1000 HOME=/home/tester VERBOSE=1 ${c.home-manager.users.tester.home.activationPackage}/activate' 2>&1 | tail -40")[1])
                raise

            # Log out and lock the home again, as after a boot.
            # The user manager can hold the home for a while after the shell exits, so end it here.
            def log_out():
                machine.send_chars("exit\n")
                machine.execute("loginctl terminate-user tester")
                machine.wait_until_fails("pgrep -u tester", timeout=60)

            log_out()
            machine.wait_until_succeeds("zfs unmount rpool/safe/home/tester", timeout=60)
            machine.succeed("zfs unload-key rpool/safe/home/tester")
            # A session without the password, such as SSH, opens it with ray-home-open through sudo.
            home_open = "runuser -u tester -- sudo -n /run/current-system/sw/bin/ray-home-open"
            import time

            start = time.monotonic()
            machine.fail(f"echo wrong | {home_open}")
            assert time.monotonic() - start >= 3, "a wrong password must wait 3 s"
            machine.fail("mountpoint -q /home/tester")
            machine.succeed(f"echo ${userPassword} | {home_open}")
            machine.succeed("mountpoint -q /home/tester")
            machine.succeed("test -e /home/tester/.config/sway/config")
            machine.succeed(f"echo ${userPassword} | {home_open}")
            # A password login next to the open home still works.
            machine.wait_until_tty_matches("2", "login: ")
            machine.send_chars("tester\n")
            machine.wait_until_tty_matches("2", "Password: ")
            machine.send_chars("${userPassword}\n")
            machine.wait_until_succeeds("pgrep -u tester -t tty2 bash", timeout=60)
            machine.succeed("mountpoint -q /home/tester")

            home = "rpool/safe/home/tester"
            passwd ="runuser -u tester -- sudo -n /run/current-system/sw/bin/ray-passwd --stdin"

            def key_takes(pw):
                return machine.execute(f"echo {pw} | zfs load-key -n {home}")[0] == 0

            def hash_now():
                return machine.succeed("cat ${hashFile}").strip()

            def assert_password(pw):
                assert key_takes(pw), f"the home key does not take {pw}"
                h = hash_now()
                shadow = machine.succeed("getent shadow tester | cut -d: -f2").strip()
                assert shadow == h, "/etc/shadow differs from the hash file"
                setting = h.rsplit("$", 1)[0]
                machine.succeed(f"test \"$(echo {pw} | mkpasswd -s -S '{setting}')\" = '{h}'")
                machine.succeed("test $(stat -c %u:%a ${hashFile}) = 0:600")

            with subtest("plain passwd for the user stops and names ray-passwd"):
                rc, out = machine.execute("runuser -u tester -- passwd < /dev/null 2>&1")
                assert rc != 0 and "ray-passwd" in out, out

            with subtest("a refused run changes nothing"):
                before = (hash_now(), machine.succeed("getent shadow tester"))
                start = time.monotonic()
                machine.fail(f"printf '%s\\n%s\\n' wrong-password ${newPassword} | {passwd}")
                assert time.monotonic() - start >= 3, "a wrong old password must wait 3 s"
                machine.fail(f"printf '%s\\n%s\\n' ${userPassword} short | {passwd}")
                machine.fail(f"printf '%s\\n%s\\n' ${userPassword} ${userPassword} | {passwd}")
                machine.fail("runuser -u tester -- sudo -n /run/current-system/sw/bin/ray-passwd < /dev/null")
                assert (hash_now(), machine.succeed("getent shadow tester")) == before
                assert key_takes("${userPassword}")

            with subtest("a change works while the home is mounted and in use"):
                machine.succeed("pgrep -u tester -t tty2 bash")
                # The last line has no newline, as from a pipe that ends without one.
                machine.succeed(f"printf '%s\\n%s' ${userPassword} ${newPassword} | {passwd}")
                assert not key_takes("${userPassword}")
                assert_password("${newPassword}")
                machine.succeed("mountpoint -q /home/tester")
                machine.succeed(f"test $(zfs get -H -o value keystatus {home}) = available")
                # The same run again finds the key done and exits 0.
                machine.succeed(f"printf '%s\\n%s\\n' ${userPassword} ${newPassword} | {passwd}")

            with subtest("a change works while the home is locked, and it stays locked"):
                log_out()
                machine.wait_until_succeeds(f"zfs unmount {home}", timeout=60)
                machine.succeed(f"zfs unload-key {home}")
                machine.succeed(f"printf '%s\\n%s\\n' ${newPassword} ${newerPassword} | {passwd}")
                assert_password("${newerPassword}")
                machine.succeed(f"test $(zfs get -H -o value keystatus {home}) = unavailable")

            with subtest("a rerun finishes a change that stopped after the key load"):
                machine.succeed("touch /run/ray-passwd.loaded")
                machine.succeed(f"echo ${newerPassword} | zfs load-key {home}")
                machine.succeed(f"printf '%s\\n%s\\n' ${newerPassword} ${lastPassword} | {passwd}")
                assert_password("${lastPassword}")
                machine.succeed(f"test $(zfs get -H -o value keystatus {home}) = unavailable")
                machine.succeed("test ! -e /run/ray-passwd.loaded")
                # Back to the state that the next subtest starts from.
                machine.succeed(f"printf '%s\\n%s\\n' ${lastPassword} ${newerPassword} | {passwd}")
                assert_password("${newerPassword}")

            with subtest("a rerun finishes a change that stopped after the key change"):
                # As a crashed run leaves it: the mark, the key loaded and changed, the old hash file.
                machine.succeed("touch /run/ray-passwd.loaded")
                machine.succeed(f"echo ${newerPassword} | zfs load-key {home}")
                machine.succeed(f"echo ${lastPassword} | zfs change-key -o keyformat=passphrase -o keylocation=prompt {home}")
                machine.succeed(f"printf '%s\\n%s\\n' ${newerPassword} ${lastPassword} | {passwd}")
                assert_password("${lastPassword}")
                machine.succeed(f"test $(zfs get -H -o value keystatus {home}) = unavailable")
                machine.succeed("test ! -e /run/ray-passwd.loaded")
                machine.succeed(f"printf '%s\\n%s\\n' ${newerPassword} ${lastPassword} | {passwd}")
                assert_password("${lastPassword}")

            with subtest("after a boot the new password logs in and opens the home"):
                machine.shutdown()
                machine.start()
                machine.wait_for_unit("multi-user.target")
                assert_password("${lastPassword}")
                machine.send_key("alt-f2")
                machine.wait_until_tty_matches("2", "login: ")
                machine.send_chars("tester\n")
                machine.wait_until_tty_matches("2", "Password: ")
                machine.send_chars("${lastPassword}\n")
                machine.wait_until_succeeds("mountpoint -q /home/tester", timeout=60)

            with subtest("a missing box pool does not stop the unlock"):
                machine.shutdown()
                machine.start()
                machine.wait_for_unit("multi-user.target")
                machine.succeed("zpool export boxpool")
                rc, out = machine.execute("echo ${privatePassphrase} | ray-unlock 2>&1")
                assert rc == 0 and "boxpool is missing" in out, out
                machine.succeed("mountpoint -q /var/lib/incus")
                machine.succeed("mountpoint -q /srv/shared")
          '';
        };
    };
}
