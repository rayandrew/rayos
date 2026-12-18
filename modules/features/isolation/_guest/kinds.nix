# The OS kinds a box can run. Each names its default image, package manager and init.
# Image names are the aliases on images.linuxcontainers.org (checked 2026-12-17).
# The Ubuntu image already has the user ubuntu with uid 1000, so that kind logs in as ubuntu.
{
  debian = {
    image = "images:debian/13";
    pm = "apt";
    init = "systemd";
    shell = "/bin/bash";
    user = "agent";
  };
  ubuntu = {
    image = "images:ubuntu/noble";
    pm = "apt";
    init = "systemd";
    shell = "/bin/bash";
    user = "ubuntu";
  };
  fedora = {
    image = "images:fedora/45";
    pm = "dnf";
    init = "systemd";
    shell = "/bin/bash";
    user = "agent";
  };
  arch = {
    image = "images:archlinux";
    pm = "pacman";
    init = "systemd";
    shell = "/bin/bash";
    user = "agent";
  };
  alpine = {
    image = "images:alpine/3.23";
    pm = "apk";
    init = "openrc";
    shell = "/bin/sh";
    user = "agent";
  };
  void = {
    image = "images:voidlinux";
    pm = "xbps";
    init = "runit";
    shell = "/bin/sh";
    user = "agent";
  };
  devuan = {
    image = "images:devuan/excalibur";
    pm = "apt";
    init = "sysvinit";
    shell = "/bin/bash";
    user = "agent";
  };
}
