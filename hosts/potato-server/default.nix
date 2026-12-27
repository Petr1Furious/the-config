{
  modulesPath,
  lib,
  pkgs,
  ...
}:
{
  imports = [
    (modulesPath + "/installer/scan/not-detected.nix")
    (modulesPath + "/profiles/qemu-guest.nix")
    ./hardware-configuration.nix
    ./disk-config.nix
    ./relay.nix
    ../../modules/nixos/base.nix
    ../../modules/nixos/claude-code.nix
    ../../modules/nixos/opencode.nix
    ../../modules/nixos/browser
    ../../modules/nixos/backup
    ../../modules/nixos/compositor
    ../../modules/nixos/postgres.nix
    ../../modules/nixos/backup-home.nix
    ../../modules/nixos/jitsi.nix
    ../../modules/nixos/nginx.nix
    ../../modules/nixos/pihole.nix
    ../../modules/nixos/immich.nix
    ../../modules/nixos/proxy.nix
    ../../modules/nixos/minecraft
    ../../modules/nixos/vms
    ../../modules/nixos/monitoring
    ../../modules/nixos/website
    ../../modules/nixos/nixarr.nix
    ../../modules/nixos/nextcloud.nix
    ../../modules/nixos/vaultwarden.nix
    ../../modules/nixos/dawarich.nix
    ../../modules/nixos/gsim.nix
    ../../modules/nixos/atuin.nix
    ../../modules/nixos/top-match.nix
    ../../modules/nixos/t3code
    ../../modules/nixos/caddy.nix
  ];

  networking.hostName = "potato-server";

  time.timeZone = lib.mkDefault "Europe/Warsaw";

  boot.loader.grub = {
    efiSupport = true;
    efiInstallAsRemovable = true;
  };

  boot.swraid.mdadmConf = ''
    PROGRAM ${pkgs.coreutils}/bin/true
  '';

  environment.systemPackages = map lib.lowPrio [
    pkgs.curl
    pkgs.gitMinimal
  ];

  networking.nftables.enable = true;
  networking.firewall.trustedInterfaces = [ "tailscale0" ];

  systemd.services.tailscaled.serviceConfig.RuntimeDirectoryMode = "0750";

  networking.firewall.allowedTCPPorts = [
    22
    80
    443
  ];
  networking.firewall.allowedUDPPorts = [
    443
  ];

  swapDevices = [
    {
      device = "/var/lib/swapfile";
      size = 16 * 1024;
    }
  ];

  system.stateVersion = "24.11";
}
