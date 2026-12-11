{
  config,
  pkgs,
  ...
}:

let
  backupDirectory = "/var/lib/top-match-backup";
  backupFile = "${backupDirectory}/topmatch.dump";
  dumpDatabase = pkgs.writeShellScript "backup-top-match-dump" ''
    set -euo pipefail
    umask 077

    ${pkgs.coreutils}/bin/install -d -m 0700 -o root -g root "${backupDirectory}"
    tmp="$(${pkgs.coreutils}/bin/mktemp "${backupDirectory}/.topmatch.dump.XXXXXX")"
    trap '${pkgs.coreutils}/bin/rm -f -- "$tmp"' EXIT

    ${config.virtualisation.docker.package}/bin/docker exec top-match-bot-postgres-1 \
      pg_dump -U topmatch -Fc topmatch > "$tmp"
    ${pkgs.coreutils}/bin/mv -f -- "$tmp" "${backupFile}"
  '';
in
{
  caddy.proxies = [
    {
      host = "top-match.ru";
      target = "http://127.0.0.1:8090";
    }
    {
      host = "db.top-match.ru";
      target = "http://127.0.0.1:8093";
    }
  ];

  services.caddy.virtualHosts."www.top-match.ru".extraConfig = ''
    redir https://top-match.ru{uri} permanent
  '';

  backup.locations.top-match = {
    hooks = {
      prevalidate = [ "${dumpDatabase}" ];
      after = [ "${pkgs.coreutils}/bin/rm -f -- ${backupFile}" ];
    };
    from = [ backupFile ];
    options = {
      backup = {
        compression = "off";
      };
    };
  };
}
