# Option types for what runs inside a box: one submodule per OS kind, the same for every
# kind but NixOS, which takes NixOS modules instead.
{ lib }:
let
  inherit (lib) mkOption types;
  kinds = import ./kinds.nix;

  # A path that exists only at run time, so a secret never lands in the Nix store.
  runtimePath =
    types.addCheck (types.strMatching "/[^\n\t]*") (p: !(lib.hasPrefix builtins.storeDir p))
    // {
      description = "absolute path outside the Nix store";
    };

  t3Channel = types.enum [
    "stable"
    "nightly"
  ];
  t3ChannelText = "The T3 releases that the box follows. The T3 app updates the box inside this channel.";

  package = types.coercedTo types.str (name: { inherit name; }) (
    types.submodule {
      options = {
        name = mkOption { type = types.str; };
        version = mkOption {
          type = types.nullOr types.str;
          default = null;
          description = "Exact version to install and keep. apt, apk and dnf only.";
        };
        hold = mkOption {
          type = types.bool;
          default = false;
          description = "Keep the installed version on upgrades. apt, dnf, pacman and xbps only.";
        };
      };
    }
  );

  source = types.submodule {
    options = {
      uri = mkOption { type = types.str; };
      suites = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "apt suites, such as `stable`.";
      };
      components = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "apt components, such as `main`.";
      };
      tag = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "apk repository tag, so only packages asked for as `name@tag` come from it.";
      };
      key = mkOption {
        type = types.nullOr (
          types.submodule {
            options = {
              url = mkOption { type = types.str; };
              sha256 = mkOption {
                type = types.str;
                description = "Hash of the key file. Nix fetches the key at build time and checks it.";
              };
              filename = mkOption {
                type = types.nullOr types.str;
                default = null;
                description = "File name the package manager needs, such as the signer name for apk.";
              };
              fingerprint = mkOption {
                type = types.nullOr types.str;
                default = null;
                description = "Key id for pacman-key. Taken from the key when unset.";
              };
            };
          }
        );
        default = null;
      };
    };
  };

  group = types.submodule {
    options = {
      gid = mkOption {
        type = types.nullOr types.ints.positive;
        default = null;
      };
      system = mkOption {
        type = types.bool;
        default = false;
      };
    };
  };

  user =
    shell:
    types.submodule {
      options = {
        uid = mkOption {
          type = types.nullOr types.ints.positive;
          default = null;
          description = "Fixed uid. It is set at create time and never changed later.";
        };
        group = mkOption {
          type = types.nullOr types.str;
          default = null;
          description = "Primary group. Unset gives the distro default.";
        };
        extraGroups = mkOption {
          type = types.listOf types.str;
          default = [ ];
        };
        home = mkOption {
          type = types.nullOr types.str;
          default = null;
        };
        shell = mkOption {
          type = types.str;
          default = shell;
        };
        system = mkOption {
          type = types.bool;
          default = false;
        };
        sudo = mkOption {
          type = types.bool;
          default = false;
          description = "Root without a password, through sudo.";
        };
      };
    };

  file = types.submodule {
    options = {
      text = mkOption {
        type = types.nullOr types.lines;
        default = null;
      };
      source = mkOption {
        type = types.nullOr types.path;
        default = null;
        description = "A file that goes into the Nix store, so never a secret.";
      };
      mode = mkOption {
        type = types.strMatching "0?[0-7]{3,4}";
        default = "0644";
      };
      user = mkOption {
        type = types.str;
        default = "root";
      };
      group = mkOption {
        type = types.str;
        default = "root";
      };
      replaceExisting = mkOption {
        type = types.bool;
        default = false;
        description = ''
          Replace a file that rayos did not write, or that someone changed since.
          The old file is kept and comes back when the entry is removed.
        '';
      };
    };
  };

  service =
    init:
    types.submodule {
      options = {
        command = mkOption {
          type = types.nonEmptyListOf types.str;
          example = [
            "/usr/bin/node"
            "/srv/app.js"
          ];
          description = "Program and arguments. The program is an absolute path, and no shell reads them.";
        };
        user = mkOption {
          type = types.str;
          default = "root";
        };
        group = mkOption {
          type = types.nullOr types.str;
          default = null;
        };
        environment = mkOption {
          type = types.attrsOf types.str;
          default = { };
        };
        environmentFile = mkOption {
          type = types.nullOr runtimePath;
          default = null;
          description = "`KEY=VALUE` lines, read as they are, with no quotes or `$` expansion.";
        };
        workingDirectory = mkOption {
          type = types.nullOr types.str;
          default = null;
        };
        restart = mkOption {
          type = types.enum [
            "always"
            "no"
          ];
          default = if init == "sysvinit" then "no" else "always";
          defaultText = lib.literalMD ''`"no"` on sysvinit, which has no supervisor, else `"always"`'';
        };
      };
    };

  tool =
    defaultUser:
    types.submodule {
      options = {
        user = mkOption {
          type = types.str;
          default = defaultUser;
        };
        install = mkOption {
          type = types.lines;
          description = "Bash that installs the tool, run as the user. It runs again when it or `version` changes.";
        };
        version = mkOption {
          type = types.str;
          default = "";
        };
      };
    };

  guest =
    kind:
    let
      k = kinds.${kind};
    in
    types.submodule (
      { config, ... }:
      {
        options = {
          image = mkOption {
            type = types.str;
            default = k.image;
            description = "Image for the first start and for ray-box rebuild.";
          };
          user = mkOption {
            type = types.str;
            default = k.user;
            defaultText = lib.literalMD ''`"ubuntu"` on ubuntu, whose image has that user, else `"agent"`'';
            description = ''
              Login user, uid 1000, with root rights. Tools and features run as this user.
              rayos takes over this user when the image has it. It never takes over another user.
            '';
          };
          packages = mkOption {
            type = types.listOf package;
            default = [ ];
            example = [
              "git"
              {
                name = "nodejs";
                version = "22.11.0-r0";
              }
            ];
            description = ''
              Distro packages. rayos installs each one and owns it, unless it was installed before.
              A package that leaves the list stays installed, unless `prune` is on.
            '';
          };
          prune = mkOption {
            type = types.bool;
            default = false;
            description = "Remove a package that leaves `packages`, if rayos installed it. Never removes other packages.";
          };
          sources = mkOption {
            type = types.attrsOf source;
            default = { };
            description = "Extra package sources, each with its signing key.";
          };
          groups = mkOption {
            type = types.attrsOf group;
            default = { };
            description = "A group that leaves the set stays, because files may still belong to it.";
          };
          users = mkOption {
            type = types.attrsOf (user k.shell);
            default = { };
            description = "Users rayos creates. A user that leaves the set is locked, not deleted, and keeps its home.";
          };
          files = mkOption {
            type = types.attrsOf file;
            default = { };
            description = "Files by absolute path. A file that leaves the set is removed, or the old file comes back.";
          };
          services = mkOption {
            type = types.attrsOf (service k.init);
            default = { };
            description = "Long-running programs, started at boot by the box's init (${k.init}).";
          };
          tools = mkOption {
            type = types.attrsOf (tool config.user);
            default = { };
            description = "Install scripts, such as for tools that only ship a curl installer. A tool that leaves the set stays installed.";
          };
          features = {
            devTools = mkOption {
              type = types.bool;
              default = false;
              description = "A build and agent tool set: compilers, Python, Node, git, ripgrep, Chromium, Xvfb.";
            };
            docker = mkOption {
              type = types.bool;
              default = false;
              description = "Docker, with the container settings it needs.";
            };
            t3 = {
              enable = mkOption {
                type = types.bool;
                default = false;
                description = "The T3 Code server. The host may open its port.";
              };
              port = mkOption {
                type = types.port;
                default = 3773;
              };
              channel = mkOption {
                type = t3Channel;
                default = "stable";
                description = t3ChannelText;
              };
            };
            codingAgents = mkOption {
              type = types.listOf (
                types.enum [
                  "claude"
                  "codex"
                ]
              );
              default = [ ];
              description = "Coding agents installed for the login user. codex needs Node, such as from `devTools`.";
            };
          };
        };
        config = {
          users.${config.user} = {
            uid = lib.mkDefault 1000;
            sudo = lib.mkDefault true;
          };
          tools = lib.mkMerge [
            (lib.mkIf (lib.elem "claude" config.features.codingAgents) {
              claude.install = lib.mkDefault "curl -fsSL https://claude.ai/install.sh | bash";
            })
            (lib.mkIf (lib.elem "codex" config.features.codingAgents) {
              codex.install = lib.mkDefault "npm install -g --prefix ~/.local @openai/codex";
            })
          ];
        };
      }
    );

  nixos = types.submodule {
    options = {
      modules = mkOption {
        type = types.listOf types.deferredModule;
        default = [ ];
        description = "NixOS modules for the box. rayos adds the container base and the ray.services options.";
      };
      config = mkOption {
        type = types.deferredModule;
        default = { };
        description = "One more NixOS module, written inline.";
      };
      specialArgs = mkOption {
        type = types.attrsOf types.raw;
        default = { };
      };
      secrets = mkOption {
        type = types.attrsOf runtimePath;
        default = { };
        example = {
          slack = "/run/secrets/slack";
        };
        description = ''
          Host files the box reads at /run/ray-secrets/<name>, read-only, there before the box boots.
          Give runtime paths, such as from sops-nix, never Nix store paths.
        '';
      };
    };
  };
in
{
  inherit
    kinds
    runtimePath
    t3Channel
    t3ChannelText
    ;
  os = types.attrTag (
    lib.mapAttrs (kind: _: mkOption { type = guest kind; }) kinds
    // {
      nixos = mkOption { type = nixos; };
    }
  );
  share = types.submodule {
    options = {
      source = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "Host folder to mount. Set this or `volume`.";
      };
      volume = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "A volume from `ray.isolation.volumes` to mount. Set this or `source`.";
      };
      path = mkOption {
        type = types.str;
        description = "Where the share shows up in the box.";
      };
      readOnly = mkOption {
        type = types.bool;
        default = true;
        description = "A writable share lets the box change host files, so turn this off only on purpose.";
      };
      shift = mkOption {
        type = types.bool;
        default = false;
        description = "Map file owners into the box with an idmapped mount. Host folders only, and the host filesystem must support it.";
      };
    };
  };
}
