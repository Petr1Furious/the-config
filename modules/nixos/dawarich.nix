{ config, ... }:

let
  hostName = "dawarich.petr1furious.me";
  address = "127.0.0.1:3010";
in
{
  services.dawarich = {
    enable = true;
    localDomain = hostName;
    configureNginx = false;
    # The module would bind this on all addresses, the socket below replaces it
    webPort = null;
  };

  systemd.sockets.dawarich-web.listenStreams = [ address ];

  caddy.proxies = [
    {
      host = hostName;
      target = "http://${address}";
      tailscaleOnly = true;
    }
  ];

  backup.locations.dawarich = {
    from = [
      "/var/lib/${config.systemd.services.dawarich-web.serviceConfig.StateDirectory}"
    ];
  };
}
