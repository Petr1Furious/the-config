{
  config,
  lib,
  pkgs,
  ...
}:

let
  docker = lib.getExe pkgs.docker;
  export_docker_host = "export DOCKER_HOST=unix:///run/user/${toString config.users.users.minecraft.uid}/docker.sock";

  make-minecraft-backups = container_names: {
    hooks = {
      prevalidate = [
        (
          ''
            ${export_docker_host}
          ''
          + (lib.concatStringsSep "\n" (
            map (name: ''
              if ${docker} container inspect ${name} >/dev/null 2>&1; then
                ${docker} exec ${name} rcon-cli save-all flush
                ${docker} exec ${name} rcon-cli save-off
              fi
            '') container_names
          ))
        )
      ];
      after = [
        (
          ''
            ${export_docker_host}
          ''
          + (lib.concatStringsSep "\n" (
            map (name: ''
              if ${docker} container inspect ${name} >/dev/null 2>&1; then
                ${docker} exec ${name} rcon-cli save-on
              fi
            '') container_names
          ))
        )
      ];
    };
  };
  fw = config.networking.firewall;
  portList =
    ports: ranges:
    lib.concatStringsSep ", " (
      map toString ports ++ map (r: "${toString r.from}-${toString r.to}") ranges
    );
  tcpAllowed = portList fw.allowedTCPPorts fw.allowedTCPPortRanges;
  udpAllowed = portList fw.allowedUDPPorts fw.allowedUDPPortRanges;

  subUid = {
    startUid = 165536;
    count = 65536;
  };
  nixbldUids = map (n: config.users.users."nixbld${toString n}".uid) (
    lib.range 1 config.nix.nrBuildUsers
  );
  restrictedUids = lib.concatStringsSep ", " (
    [
      (toString config.users.users.minecraft.uid)
      "${toString subUid.startUid}-${toString (subUid.startUid + subUid.count - 1)}"
    ]
    ++ map toString nixbldUids
  );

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
    # Pinned so minecraft-egress can match them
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

  networking.nftables.tables.minecraft-egress = {
    family = "inet";
    content = ''
      chain output {
        type filter hook output priority filter; policy accept;
        meta skuid != { ${restrictedUids} } accept
        ct state established,related accept
        ip daddr 100.64.0.0/10 reject
        ip6 daddr fd7a:115c:a1e0::/48 reject
        fib daddr type local tcp dport { ${tcpAllowed} } accept
        fib daddr type local udp dport { ${udpAllowed} } accept
        fib daddr type local reject
        ip daddr { 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16, 169.254.0.0/16 } reject
        ip6 daddr { fc00::/7, fe80::/10 } reject
      }
    '';
  };

  backup.locations = {
    minigames =
      make-minecraft-backups [
        "minigames-main"
        "minigames-bedwars"
      ]
      // {
        from = [ "/home/minecraft/minigames" ];
        cron = "0 8 * * *";
      };
  }
  // make-launcher-backups [
    "potato-launcher"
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
