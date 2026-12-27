{
  config,
  lib,
  pkgs,
  ...
}:

let
  virsh = "${lib.getExe' pkgs.libvirt "virsh"} --connect qemu:///system";
in
{
  services.logind.settings.Login.HandlePowerKey = "ignore";

  services.acpid = {
    enable = true;
    powerEventCommands = "${lib.getExe' config.systemd.package "systemctl"} start --no-block win11-power-button.service";
  };

  systemd.services.win11-power-button = {
    description = "Start or shut down the Windows VM";
    serviceConfig.Type = "oneshot";
    script = ''
      if [ "$(${virsh} domstate win11)" = "shut off" ]; then
        ${virsh} start win11
      else
        ${virsh} shutdown win11
      fi
    '';
  };
}
