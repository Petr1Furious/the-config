{
  config,
  secrets,
  ...
}:

let
  webPort = 8081;
in
{
  services.pihole-ftl = {
    enable = true;
    queryLogDeleter.enable = true;

    lists = [
      {
        url = "https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts";
        description = "Steven Black's unified adlist";
      }
      {
        url = "https://cdn.jsdelivr.net/gh/hagezi/dns-blocklists@latest/adblock/pro.txt";
        description = "HaGeZi Pro";
      }
    ];

    settings.dns = {
      listeningMode = "SINGLE";
      interface = "tailscale0";

      upstreams = [
        "1.1.1.1"
        "1.0.0.1"
      ];
    };
  };

  services.pihole-web = {
    enable = true;
    ports = [ { port = webPort; } ];
  };

  age.secrets.pihole-env.file = secrets + "/pihole-env.age";
  systemd.services.pihole-ftl.serviceConfig.EnvironmentFile = config.age.secrets.pihole-env.path;

  # Upstream's setup script re-POSTs every configured list, so it exits 1 once
  # one is already present, which is every run after the first.
  # But it also masks other exit-1 failures.
  systemd.services.pihole-ftl-setup.serviceConfig.SuccessExitStatus = [ 1 ];

  # Restart FTL once gravity is final to avoid a race between the systemd units.
  systemd.services.pihole-ftl-setup.serviceConfig.ExecStartPost =
    "+${config.systemd.package}/bin/systemctl --no-block try-restart pihole-ftl.service";

  # Refresh blocklists weekly.
  systemd.timers.pihole-ftl-setup = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "weekly";
      Persistent = true;
      RandomizedDelaySec = "1h";
    };
  };

  networking.firewall.interfaces."tailscale0" = {
    allowedUDPPorts = [ 53 ];
    allowedTCPPorts = [
      53
      webPort
    ];
  };

  services.tailscale.extraSetFlags = [ "--accept-dns=false" ];
}
