{
  pkgs,
  ...
}:
{
  boot.kernelModules = [
    "i2c-dev"
    "i2c-piix4"
  ];

  boot.kernelParams = [ "acpi_enforce_resources=lax" ];

  services.udev.packages = [ pkgs.openrgb ];

  systemd.services.rgb-off = {
    description = "Disable RGB LEDs";
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${pkgs.openrgb}/bin/openrgb --noautoconnect --mode off";
      User = "root";
      RemainAfterExit = true;
    };
  };
}
