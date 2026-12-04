{
  pkgs,
  ...
}:

# Client side of the transparent relay. The Selectel host (82.148.28.127) DNATs
# all its ports to this host over the WireGuard tunnel below, preserving the
# original client source IPs. This host must therefore:
#   - accept relayed packets whose source is an arbitrary public client IP
#     (checkReversePath = "loose", otherwise strict rp_filter drops them), and
#   - send replies for src 10.99.0.2 back through the tunnel (policy routing),
#     while leaving this host's own default route / egress untouched.
# See scripts/relay-setup.sh and hosts/potato-server/default.nix.

let
  relayHost = "82.148.28.127";
  relayEndpoint = "${relayHost}:51820";
  selectelPubKey = "T9YQizWRyzmPnG1343AxK8ad82MM0L6g5abrsSp2QXk="; # from relay-setup.sh phase 1
  wgSelf = "10.99.0.2";
  tunTable = 100;
  relayMark = "0x100"; # clear of tailscale's 0xff0000 bits
  wgPort = 51820; # WireGuard endpoint port — must NOT be hairpinned (keeps the tunnel up)
  mgmtSshPort = 2222; # Selectel's own sshd — leave reachable directly
in
{
  # Not wg0: nixarr's VPN namespace is hardcoded to "wg" and VPN-Confinement
  # creates its tunnel as wg0 in the host namespace before moving it.
  networking.wireguard.interfaces.wg-relay = {
    ips = [ "${wgSelf}/30" ];
    mtu = 1420;
    privateKeyFile = "/var/lib/wireguard/wg0.key";
    generatePrivateKeyFile = true;
    # clients have arbitrary source IPs (allowedIPs 0.0.0.0/0), but we must NOT
    # let wireguard hijack the default route — routing is done manually below.
    allowedIPsAsRoutes = false;

    peers = [
      {
        publicKey = selectelPubKey;
        endpoint = relayEndpoint;
        allowedIPs = [ "0.0.0.0/0" ];
        persistentKeepalive = 25;
      }
    ];

    # Only traffic whose *source* is the tunnel address is sent back over the
    # tunnel; everything else this host originates uses the normal default route.
    #
    # NAT hairpin: this host's own public services resolve to the relay IP. A
    # packet sent there would come back over the tunnel with this host's own
    # public IP as source and never complete (the un-DNAT only exists on the
    # relay). So redirect our own outbound traffic to the relay IP straight to
    # the local tunnel address instead — except the WireGuard port (would break
    # the tunnel) and the relay's own management SSH port.
    postSetup = ''
      ${pkgs.iproute2}/bin/ip rule add from ${wgSelf} table ${toString tunTable} priority 100 || true
      ${pkgs.iproute2}/bin/ip route replace default dev wg-relay table ${toString tunTable}
    '';
    postShutdown = ''
      ${pkgs.iproute2}/bin/ip rule del from ${wgSelf} table ${toString tunTable} priority 100 || true
      ${pkgs.iproute2}/bin/ip route flush table ${toString tunTable} || true
    '';
  };

  networking.nftables.tables.relay-hairpin = {
    family = "ip";
    content = ''
      chain output {
        type nat hook output priority dstnat; policy accept;
        ip daddr ${relayHost} tcp dport != ${toString mgmtSshPort} dnat to ${wgSelf}
        ip daddr ${relayHost} udp dport != ${toString wgPort} dnat to ${wgSelf}
      }

      # The same for traffic this host forwards, from containers and VMs.
      chain prerouting {
        type nat hook prerouting priority dstnat; policy accept;
        iifname != "wg-relay" ip daddr ${relayHost} tcp dport != ${toString mgmtSshPort} dnat to ${wgSelf}
        iifname != "wg-relay" ip daddr ${relayHost} udp dport != ${toString wgPort} dnat to ${wgSelf}
      }
    '';
  };

  # Relayed packets arrive on wg-relay with public client source IPs whose
  # route is via eth0, not wg-relay — strict reverse-path filtering would drop
  # them.
  networking.firewall.checkReversePath = "loose";

  # Relayed connections that this host forwards on (e.g. into a VM) get replies
  # whose source is the forward target, not ${wgSelf}, so the source rule above
  # misses them. Mark the connection instead and route its replies by the mark.
  networking.nftables.tables.relay-return = {
    family = "ip";
    content = ''
      chain prerouting {
        type filter hook prerouting priority mangle; policy accept;
        iifname "wg-relay" ct state new ct mark set ct mark | ${relayMark}
        iifname != "wg-relay" ct mark & ${relayMark} == ${relayMark} meta mark set meta mark | ${relayMark}
      }
    '';
  };
  # Before both tunnel rules, local networks (VMs, docker, the VPN netns) keep
  # their own routes: replies to hairpinned connections from them would
  # otherwise match "from ${wgSelf}" and leave through the tunnel.
  systemd.services.relay-return-rule = {
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = [
        "${pkgs.iproute2}/bin/ip rule add table main suppress_prefixlength 0 priority 98"
        "${pkgs.iproute2}/bin/ip rule add fwmark ${relayMark}/${relayMark} table ${toString tunTable} priority 99"
      ];
      ExecStop = [
        "${pkgs.iproute2}/bin/ip rule del table main suppress_prefixlength 0 priority 98"
        "${pkgs.iproute2}/bin/ip rule del fwmark ${relayMark}/${relayMark} table ${toString tunTable} priority 99"
      ];
    };
  };
}
