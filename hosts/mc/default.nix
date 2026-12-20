{
  lib,
  pkgs,
  modulesPath,
  ...
}:

# First disk was made on the host with
#   nix build .#nixosConfigurations.mc.config.system.build.image
#   install -o vms -g kvm -m 600 result/*.img /var/lib/vms/mc/disk.img
#   truncate -s 240G /var/lib/vms/mc/disk.img

let
  net = import ../../modules/nixos/vms/net.nix lib 1;
  keys = import ../../keys.nix;
  exp = import ./experimental.nix;
  memberKeys = [
    "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQDVu8etcldhq3qqOfSOCv10RHaIm6gJe+STWnuT/L461c7ftpfTU3pQsl2N6Tl2oeVKQaDsAgxnGZfqmzbDcZ+gFKRUPZ8FvYT/6sk+RuqgowBEVmtUrr6MOC0ydoMz4aqG0XBkICHvpm652YmgGqp0QN9Rd4QU7yvjKGIwwf5mfYd06HUD8J3zuJqRZFVcA0bfEU/oOJh3MV6Eha412XI3Zx866aYgOntbl0Y2sRUZoSbUhezyVw1rJcJEIQdTcL5HjhCoMcvm/6PaMLdwfsxCqnTt9qTD4V/22nIBooypN1HNnmk2AIDZLzOw2A30rhdfC3bOGYmB7LG13zCe1Av7"
  ];
  ciKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJcuKCKFYDBgIpZSbJ1u1Q7hopj5dNtOTrWs+kKzIM4F potato-launcher-ci-key-2026-11";

  # Only net.mosh's ports reach this VM, so default mosh-server to them
  mosh = pkgs.symlinkJoin {
    name = "mosh-vm";
    paths = [ pkgs.mosh ];
    postBuild = ''
      rm $out/bin/mosh-server
      cat > $out/bin/mosh-server <<'EOF'
      #!${pkgs.runtimeShell}
      if [ "$1" = new ] && ! printf '%s\n' "$@" | grep -q '^-p'; then
        shift
        set -- new -p ${toString net.mosh.from}:${toString net.mosh.to} "$@"
      fi
      exec ${pkgs.mosh}/bin/mosh-server "$@"
      EOF
      chmod +x $out/bin/mosh-server
    '';
  };

  rcon =
    containers: command:
    lib.concatMapStrings (c: ''
      timeout 120 ${pkgs.docker}/bin/docker exec ${c} rcon-cli ${command} >/dev/null 2>&1 || true
    '') containers;

  backup =
    name:
    {
      paths,
      exclude ? [ ],
      schedule ? "daily",
      containers ? [ ],
    }:
    {
      services.restic.backups.${name} = {
        repository = net.backupRepo;
        passwordFile = "/run/credentials/restic-backups-${name}.service/restic-password";
        initialize = true;
        inherit paths exclude;
        backupPrepareCommand = lib.mkIf (containers != [ ]) (
          rcon containers "save-all flush" + rcon containers "save-off"
        );
        backupCleanupCommand = lib.mkIf (containers != [ ]) (rcon containers "save-on");
        timerConfig = {
          OnCalendar = schedule;
          RandomizedDelaySec = "15m";
          Persistent = true;
        };
      };
      systemd.services."restic-backups-${name}".serviceConfig.ImportCredential = "restic-password";
    };
in
{
  imports = [
    (modulesPath + "/profiles/qemu-guest.nix")
    (modulesPath + "/virtualisation/disk-image.nix")
    ./potato-deploy.nix

    (backup "minigames" {
      paths = [ "/home/minecraft/minigames" ];
      exclude = [ "/home/minecraft/minigames/dev" ];
      schedule = "08:00";
      containers = [
        "minigames-main"
        "minigames-bedwars"
      ];
    })
    (backup "potato-launcher" {
      paths = [ "/home/minecraft/srv/potato-launcher" ];
      exclude = [ "/home/minecraft/srv/potato-launcher/state/workdir" ];
    })
  ];

  image.format = "raw";
  boot.loader.efi.canTouchEfiVariables = false;

  time.timeZone = "Europe/Warsaw";

  networking.hostName = "mc";
  networking.useNetworkd = true;
  networking.useDHCP = false;
  networking.firewall.enable = false;
  # Only root may reach the host's backup gateway: anyone else, containers
  # included, could plant or remove its lock files and stall pruning.
  networking.nftables = {
    enable = true;
    tables.backup-gateway = {
      family = "inet";
      content = ''
        chain output {
          type filter hook output priority filter; policy accept;
          ip daddr ${net.hostAddr} tcp dport ${toString net.gatewayPort} meta skuid != 0 reject
        }
        chain forward {
          type filter hook forward priority filter; policy accept;
          ip daddr ${net.hostAddr} tcp dport ${toString net.gatewayPort} reject
        }
      '';
    };
  };
  systemd.network.networks."10-uplink" = {
    matchConfig.MACAddress = net.mac;
    address = [ "${net.vmAddr}/30" ];
    gateway = [ net.hostAddr ];
    dns = [
      "1.1.1.1"
      "8.8.8.8"
    ];
    linkConfig.MTUBytes = toString net.mtu;
  };

  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      PermitRootLogin = "no";
    };
  };
  users.users.minecraft = {
    isNormalUser = true;
    uid = 1000;
    shell = pkgs.zsh;
    extraGroups = [
      "wheel"
      "docker"
    ];
    openssh.authorizedKeys.keys =
      keys.owner
      ++ memberKeys
      ++ [
        ciKey
        keys.vmAdmin
      ];
  };

  # home manager configuration is defined separately at homeConfigurations."experimental@mc"
  users.users.${exp.user} = {
    isNormalUser = true;
    inherit (exp) uid home;
    shell = pkgs.zsh;
    linger = true;
    # mctest copies its templates from the dev server
    homeMode = "750";
    packages = [ pkgs.home-manager ];
    openssh.authorizedKeys.keys = keys.owner ++ memberKeys ++ [ keys.vmAdmin ] ++ exp.keys;
  };
  virtualisation.docker.rootless.enable = true;
  systemd.user.services.docker.unitConfig.ConditionUser = lib.mkForce exp.user;
  systemd.tmpfiles.rules = [ "d ${exp.dir} 0755 ${exp.user} users -" ];

  security.sudo.wheelNeedsPassword = false;
  # The shared home profile installs plain mosh, and the user profile comes first in PATH.
  home-manager.users.minecraft.home.packages = [ (lib.hiPrio mosh) ];
  programs.zsh = {
    enable = true;
    enableGlobalCompInit = false;
  };
  nixpkgs.config.allowUnfree = true;

  virtualisation.docker.enable = true;
  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];
  environment.systemPackages = [
    mosh
    pkgs.ghostty.terminfo
    pkgs.git
    pkgs.restic
  ];
  services.fstrim.enable = true;

  # Reclaiming cold cache turns it into free memory the host gets back.
  systemd.services.reclaim-cold-cache = {
    serviceConfig.Type = "oneshot";
    script = ''
      cold=$(${pkgs.gawk}/bin/awk '/^Inactive\(file\):/ { print $2 }' /proc/meminfo)
      echo "''${cold}K" > /sys/fs/cgroup/memory.reclaim || true
      echo 1 > /proc/sys/vm/compact_memory
    '';
  };
  systemd.timers.reclaim-cold-cache = {
    wantedBy = [ "timers.target" ];
    timerConfig.OnCalendar = "*:0/5";
  };

  # For restoring by hand: `sudo -i restic snapshots`, `sudo -i restic restore …`.
  environment.variables = {
    RESTIC_REPOSITORY = net.backupRepo;
    RESTIC_PASSWORD_FILE = "/run/credentials/@system/restic-password";
  };

  system.stateVersion = "26.05";
}
