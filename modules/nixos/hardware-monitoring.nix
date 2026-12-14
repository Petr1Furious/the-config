{
  config,
  pkgs,
  ...
}:

let
  nodePort = 9100;
in
{
  environment.systemPackages = with pkgs; [
    lm_sensors
    smartmontools
    nvme-cli
    dmidecode
    lshw
    pciutils
    usbutils
    ethtool
    powertop
    config.boot.kernelPackages.turbostat
  ];

  services.smartd.enable = true;
  hardware.rasdaemon.enable = true;

  services.prometheus.exporters.node = {
    enable = true;
    port = nodePort;
    enabledCollectors = [ "systemd" ];
  };

  services.prometheus.exporters.nvidia-gpu.enable = true;
  services.prometheus.exporters.smartctl.enable = true;
  services.prometheus.exporters.rasdaemon = {
    enable = true;
    enabledCollectors = [ ];
  };

  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [
    nodePort
    config.services.prometheus.exporters.nvidia-gpu.port
    config.services.prometheus.exporters.smartctl.port
    config.services.prometheus.exporters.rasdaemon.port
  ];
}
