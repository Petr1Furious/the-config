{
  config,
  lib,
  pkgs,
  ...
}:
let
  t3code = pkgs.callPackage ./package.nix { };
  port = 3773;
  user = "petrtsopa";
  home = config.users.users.${user}.home;
in
{
  environment.systemPackages = [ t3code ];

  systemd.services.t3code = {
    wantedBy = [ "multi-user.target" ];
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    # home-manager's claude is a wrapper adding --plugin-dir (e.g. for skills, MCP servers)
    path = [
      "/etc/profiles/per-user/${user}"
      "/run/current-system/sw"
    ];
    serviceConfig = {
      User = user;
      WorkingDirectory = home;
      ExecStart = "${lib.getExe t3code} serve --host 127.0.0.1 --port ${toString port} ${home}";
      Restart = "on-failure";
    };
  };

  caddy.proxies = [
    {
      host = "t3.petr1furious.me";
      target = "http://127.0.0.1:${toString port}";
      tailscaleOnly = true;
    }
  ];
}
