{
  pkgs,
  ...
}:
{
  imports = [ ./power-button.nix ];

  boot = {
    kernelModules = [
      "vfio_pci"
      "vfio"
      "vfio_iommu_type1"
    ];
  };
  boot.kernelParams = [
    "amd_iommu=on"
    "iommu=pt"
  ];

  virtualisation.libvirtd = {
    enable = true;
    qemu = {
      vhostUserPackages = with pkgs; [ virtiofsd ];
      swtpm.enable = true;
    };
    hooks.qemu."gpu-switch" = "/etc/libvirt-hooks/gpu-switch";
  };

  environment.etc."libvirt-hooks/gpu-switch".source = pkgs.runCommand "gpu-switch-hook" { } ''
    install -Dm755 ${./scripts/gpu-switch.sh} $out
  '';
  virtualisation.spiceUSBRedirection.enable = true;

  programs.virt-manager.enable = true;

  systemd.services.libvirt-net-default = {
    description = "Define & autostart the default NAT libvirt network";
    after = [ "libvirtd.service" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = pkgs.writeShellScript "setup-libvirt-network" ''
        ${pkgs.libvirt}/bin/virsh --connect qemu:///system net-define ${./default-net.xml}
        ${pkgs.libvirt}/bin/virsh --connect qemu:///system net-autostart default
        ${pkgs.libvirt}/bin/virsh --connect qemu:///system net-start default || true
      '';
    };
    restartIfChanged = true;
    wantedBy = [ "multi-user.target" ];
  };

  systemd.services.libvirt-domain-win11 = {
    description = "Define Windows 11 VM in libvirt";
    after = [ "libvirt-net-default.service" ];
    wants = [ "libvirt-net-default.service" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = ''
        ${pkgs.libvirt}/bin/virsh --connect qemu:///system define ${./win11.xml}
      '';
    };
    restartIfChanged = true;
    wantedBy = [ "multi-user.target" ];
  };
}
