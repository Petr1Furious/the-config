{
  config,
  lib,
  ...
}:

let
  fw = config.networking.firewall;
  portList =
    ports: ranges:
    lib.concatStringsSep ", " (
      map toString ports ++ map (r: "${toString r.from}-${toString r.to}") ranges
    );
  tcpAllowed = portList fw.allowedTCPPorts fw.allowedTCPPortRanges;
  udpAllowed = portList fw.allowedUDPPorts fw.allowedUDPPortRanges;

  tcpServed = lib.concatStringsSep ", " (
    [ tcpAllowed ] ++ map toString config.untrustedEgress.servedTCPPorts
  );

  nixbldUids = map (n: toString config.users.users."nixbld${toString n}".uid) (
    lib.range 1 config.nix.nrBuildUsers
  );
in
{
  options.untrustedEgress = {
    uids = lib.mkOption {
      type = with lib.types; listOf str;
      default = [ ];
    };
    servedTCPPorts = lib.mkOption {
      type = with lib.types; listOf (either port str);
      default = [ ];
    };
  };

  config.networking.nftables.tables.untrusted-egress = {
    family = "inet";
    content = ''
      chain output {
        type filter hook output priority filter; policy accept;
        meta skuid != { ${lib.concatStringsSep ", " (config.untrustedEgress.uids ++ nixbldUids)} } accept
        # Otherwise they could take over a free port that local clients expect a
        # service on, like ::1 when the service only listens on 127.0.0.1.
        fib daddr type local ct direction reply tcp sport != { ${tcpServed} } reject
        fib daddr type local ct direction reply udp sport != { ${udpAllowed} } reject
        ct state established,related accept
        ip saddr 100.64.0.0/10 reject
        ip6 saddr fd7a:115c:a1e0::/48 reject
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
}
