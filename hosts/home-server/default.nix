{
  config,
  lib,
  ...
}:

{
  imports = [
    ./hardware-configuration.nix
    ./mounts.nix
    ../../modules/nixos/base.nix
    ../../modules/nixos/claude-code.nix
    ../../modules/nixos/opencode.nix
    ../../modules/nixos/qemu
    ../../modules/nixos/openrgb
    ../../modules/nixos/hardware-monitoring.nix
    ../../modules/nixos/t3code
    ../../modules/nixos/caddy.nix
    ../../modules/nixos/llama-cpp.nix
  ];

  t3code.host = "t3-home.petr1furious.me";
  llama-cpp.host = "llm.petr1furious.me";
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  networking.hostName = "home-server";

  time.timeZone = lib.mkDefault "Europe/Copenhagen";

  users.users.petrtsopa.extraGroups = [
    "docker"
    "libvirtd"
  ];

  virtualisation.docker.enable = true;

  boot = {
    kernel.sysctl = {
      "vm.compaction_proactiveness" = 0;
    };
    kernelModules = [
      "nvidia"
      "nvidia_uvm"
      "nct6775"
    ];
    blacklistedKernelModules = [
      "nouveau"
      # prevent display stack from coming up on the host
      "nvidia_drm"
      "nvidia_modeset"
      "nvidiafb"
    ];
  };

  hardware.graphics.enable = true;

  hardware.nvidia = {
    modesetting.enable = false;
    nvidiaPersistenced = false;
    open = false;
    package = config.boot.kernelPackages.nvidiaPackages.stable;
  };

  # hardware.nvidia-container-toolkit.enable = true;

  services.xserver.videoDrivers = [ "nvidia" ];

  environment.systemPackages = [
    config.hardware.nvidia.package
  ];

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

  system.stateVersion = "24.11"; # Do not touch this value unless you know what you are doing.
}
