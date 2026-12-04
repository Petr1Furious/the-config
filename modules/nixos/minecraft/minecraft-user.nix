{
  config,
  lib,
  pkgs,
  ...
}:

let
  docker = lib.concatStringsSep " " [
    "${lib.getExe' pkgs.coreutils "timeout"} -k 10 120"
    "${lib.getExe' pkgs.util-linux "runuser"} -u minecraft --"
    "${lib.getExe pkgs.docker} -H unix:///run/user/${toString config.users.users.minecraft.uid}/docker.sock"
  ];

  make-minecraft-backups = container_names: {
    hooks = {
      prevalidate = [
        (lib.concatStringsSep "\n" (
          map (name: ''
            if ${docker} container inspect ${name} >/dev/null 2>&1; then
              ${docker} exec ${name} rcon-cli save-all flush
              ${docker} exec ${name} rcon-cli save-off
            fi
          '') container_names
        ))
      ];
      after = [
        (lib.concatStringsSep "\n" (
          map (name: ''
            if ${docker} container inspect ${name} >/dev/null 2>&1; then
              ${docker} exec ${name} rcon-cli save-on
            fi
          '') container_names
        ))
      ];
    };
  };
  subUid = {
    startUid = 165536;
    count = 65536;
  };

  make-launcher-backups =
    launcher-names:
    builtins.listToAttrs (
      map (launcher-name: {
        name = launcher-name;
        value = {
          from = [
            "/home/minecraft/srv/${launcher-name}"
          ];
          options.backup.exclude = [
            "/home/minecraft/srv/${launcher-name}/state/workdir"
          ];
        };
      }) launcher-names
    );
in
{
  users.users.minecraft = {
    isNormalUser = true;
    linger = true;
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJYb7/Z36wmmKSdZ9RCvMtyb2LB5RATwNJFwftJ56VFz personal-macbook-2026-08"
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAwFnjh88nmFf8hUcE20aYhkul2RN6gghrZUVJ1hxwoa second-macbook-2026-08"
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGBPXCsXxvBzf7idsv8VhUwKc9+GM5vsGJ78HhjGxLyX phone-2026-08"
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJcuKCKFYDBgIpZSbJ1u1Q7hopj5dNtOTrWs+kKzIM4F potato-launcher-ci-key-2026-11"
      "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQDVu8etcldhq3qqOfSOCv10RHaIm6gJe+STWnuT/L461c7ftpfTU3pQsl2N6Tl2oeVKQaDsAgxnGZfqmzbDcZ+gFKRUPZ8FvYT/6sk+RuqgowBEVmtUrr6MOC0ydoMz4aqG0XBkICHvpm652YmgGqp0QN9Rd4QU7yvjKGIwwf5mfYd06HUD8J3zuJqRZFVcA0bfEU/oOJh3MV6Eha412XI3Zx866aYgOntbl0Y2sRUZoSbUhezyVw1rJcJEIQdTcL5HjhCoMcvm/6PaMLdwfsxCqnTt9qTD4V/22nIBooypN1HNnmk2AIDZLzOw2A30rhdfC3bOGYmB7LG13zCe1Av7"
    ];
    shell = pkgs.zsh;
    uid = 1002;
    # Pinned so untrusted-egress can match them
    autoSubUidGidRange = false;
    subUidRanges = [ subUid ];
    subGidRanges = [
      {
        startGid = subUid.startUid;
        inherit (subUid) count;
      }
    ];
  };

  virtualisation.docker.rootless = {
    enable = true;
    extraPackages = [ pkgs.passt ];
    daemon.settings.dns = [
      "1.1.1.1"
      "8.8.8.8"
    ];
  };
  systemd.user.services.docker.environment = {
    DOCKERD_ROOTLESS_ROOTLESSKIT_NET = "pasta";
    DOCKERD_ROOTLESS_ROOTLESSKIT_PORT_DRIVER = "implicit";
    DOCKERD_ROOTLESS_ROOTLESSKIT_DISABLE_HOST_LOOPBACK = "false";
  };

  untrustedEgress.uids = [
    (toString config.users.users.minecraft.uid)
    "${toString subUid.startUid}-${toString (subUid.startUid + subUid.count - 1)}"
  ];

  backup.locations = {
    minigames =
      make-minecraft-backups [
        "minigames-main"
        "minigames-bedwars"
      ]
      // {
        from = [ "/home/minecraft/minigames" ];
        options.backup.exclude = [ "/home/minecraft/minigames/dev" ];
        cron = "0 8 * * *";
      };
  }
  // make-launcher-backups [
    "potato-launcher"
  ];

  services.openssh.extraConfig = ''
    Match User minecraft
      AllowAgentForwarding no
  '';

  systemd.slices."user-${toString config.users.users.minecraft.uid}" = {
    overrideStrategy = "asDropin";
    sliceConfig = {
      MemoryMax = "40G";
      TasksMax = 8192;
    };
  };

  untrustedEgress.servedTCPPorts = [
    8001
    8002
    8100
    8101
    8517
    3876
    "25590-25591" # minecraft-dev
    "25600-25629" # mctest
  ];

  caddy.proxies = [
    {
      host = "mmap.hseminecraft.ru";
      target = "http://localhost:8101";
    }
    {
      host = "metro.hseminecraft.ru";
      target = "http://localhost:3876";
    }
    {
      host = "map.hseminecraft.ru";
      target = "http://localhost:8100";
    }
    {
      host = "upload.hseminecraft.ru";
      target = "http://localhost:8517";
    }
    {
      host = "mc.petr1furious.me";
      target = "http://127.0.0.1:8001";
    }
    {
      host = "mc-dev.petr1furious.me";
      target = "http://127.0.0.1:8002";
    }
    {
      host = "hseminecraft.ru";
      target = "http://127.0.0.1:8001";
    }
  ];
}
