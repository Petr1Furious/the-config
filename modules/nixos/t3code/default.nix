{
  config,
  lib,
  pkgs-unstable,
  ...
}:
let
  inherit (pkgs-unstable) t3code;
  port = 3773;
  user = "petrtsopa";
  home = config.users.users.${user}.home;
in
{
  options.t3code.host = lib.mkOption {
    type = lib.types.str;
    default = "t3.petr1furious.me";
  };

  config = {
    environment.systemPackages = [ t3code ];

    # The Atuin daemon's socket is in the runtime dir, which otherwise exists only while logged in.
    users.users.${user}.linger = true;

    systemd.services.t3code = {
      wantedBy = [ "multi-user.target" ];
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      environment.XDG_RUNTIME_DIR = "/run/user/1000";
      # home-manager's claude is a wrapper adding --plugin-dir (e.g. for skills, MCP servers)
      path = [
        "/etc/profiles/per-user/${user}"
        "/run/current-system/sw"
      ];
      serviceConfig = {
        User = user;
        WorkingDirectory = home;
        ExecStart = "${lib.getExe' t3code "t3"} serve --host 127.0.0.1 --port ${toString port} ${home}";
        Restart = "on-failure";
      };
    };

    caddy.proxies = [
      {
        host = config.t3code.host;
        target = "http://127.0.0.1:${toString port}";
        tailscaleOnly = true;
      }
    ];
  };
}
