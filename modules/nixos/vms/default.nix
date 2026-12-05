{
  config,
  lib,
  pkgs,
  secrets,
  ...
}:

let
  cfg = config.vms;
  uplink = "enp6s0";
  private = "10.0.0.0/8, 100.64.0.0/10, 169.254.0.0/16, 172.16.0.0/12, 192.168.0.0/16";
  ip = "${pkgs.iproute2}/bin/ip";

  tap = name: "vm-${name}";
  stateDir = name: "/var/lib/vms/${name}";
  net = vm: import ./net.nix lib vm.index;
  portSet = ports: lib.concatMapStringsSep ", " toString ports;
  forEachVm = f: lib.concatStringsSep "\n" (lib.mapAttrsToList f cfg);
  portList = with lib.types; listOf (either port str);

  inherit (import ./net.nix lib 0) gatewayPort;
  mss = (import ./net.nix lib 0).mtu - 40;
  backupRemote = name: "b2:potato-backups631/vms/${name}";
  backupSecret = name: kind: config.age.secrets."vm-${name}-${kind}".path;
  backedUp = lib.filterAttrs (_: vm: vm.backup) cfg;
  allCredentials =
    name: vm:
    vm.credentials // lib.optionalAttrs vm.backup { restic-password = "vm-${name}-restic-password"; };

  vmOptions = {
    options = with lib; {
      index = mkOption {
        type = types.ints.between 1 254;
        description = "Picks the VM's addresses, see ./net.nix.";
      };
      vcpu = mkOption {
        type = types.ints.positive;
        default = 16;
      };
      memGB = mkOption {
        type = types.ints.positive;
        default = 2;
      };
      publicTCP = mkOption {
        type = portList;
        default = [ ];
      };
      publicUDP = mkOption {
        type = portList;
        default = [ ];
      };
      tailnetTCP = mkOption {
        type = portList;
        default = [ ];
      };
      sshPort = mkOption {
        type = types.nullOr types.port;
        default = null;
        description = "Host port forwarded to the VM's sshd.";
      };
      sshUser = mkOption {
        type = types.str;
        default = "root";
        description = "User `ssh <name>` logs in as; it must accept keys.vmAdmin.";
      };
      credentials = mkOption {
        type = types.attrsOf types.str;
        default = { };
        example = {
          runner-token = "some-runner-token";
        };
        description = ''
          Credential name -> agenix secret, handed to
          the VM as a systemd credential (/run/credentials/@system/<name>)
        '';
      };
      backup = mkEnableOption ''
        the host side of the VM's own restic backups: an append-only gateway
        to B2 on port ${toString gatewayPort}, the repository password as a
        credential, pruning and alerts. Needs the secrets vm-<name>-b2-env
        (prefix-scoped key) and vm-<name>-restic-password'';
    };
  };

  vmService =
    name: vm:
    let
      n = net vm;
      qmp = "${stateDir name}/qmp.sock";
      powerdown = pkgs.writeShellScript "vm-${name}-powerdown" ''
        { printf '%s\n' '{"execute":"qmp_capabilities"}' '{"execute":"system_powerdown"}'; sleep 1; } \
          | ${lib.getExe pkgs.socat} - UNIX-CONNECT:${qmp} >/dev/null
        while kill -0 "$MAINPID" 2>/dev/null; do sleep 1; done
      '';
    in
    {
      description = "VM ${name}";
      wantedBy = [ "multi-user.target" ];
      after = [ "network.target" ];
      serviceConfig = {
        User = "vms";
        Group = "kvm";
        ExecStartPre = [
          "-+${ip} tuntap del ${tap name} mode tap"
          "+${ip} tuntap add ${tap name} mode tap user vms"
          "+${ip} addr add ${n.hostAddr}/30 dev ${tap name}"
          "+${ip} link set ${tap name} mtu ${toString n.mtu} up"
          "+${pkgs.procps}/bin/sysctl -qw net.ipv6.conf.${tap name}.disable_ipv6=1"
        ];
        ExecStart = lib.concatStringsSep " " (
          [
            "${pkgs.qemu_kvm}/bin/qemu-system-x86_64"
            "-name ${name} -machine q35,accel=kvm -cpu host"
            "-smp ${toString vm.vcpu} -m ${toString vm.memGB}G"
            "-nodefaults -display none -serial stdio"
            "-bios ${pkgs.OVMF.fd}/FV/OVMF.fd"
            "-drive file=${stateDir name}/disk.img,format=raw,if=virtio,discard=unmap,cache=none,aio=io_uring"
            "-netdev tap,id=net0,ifname=${tap name},script=no,downscript=no"
            "-device virtio-net-pci,netdev=net0,mac=${n.mac}"
            "-device virtio-balloon-pci,free-page-reporting=on,deflate-on-oom=on"
            "-device virtio-rng-pci"
            "-qmp unix:${qmp},server=on,wait=off"
            "-sandbox on,obsolete=deny,elevateprivileges=deny,spawn=deny,resourcecontrol=deny"
          ]
          ++ lib.mapAttrsToList (cred: _: "-fw_cfg name=opt/io.systemd.credentials/${cred},file=%d/${cred}") (
            allCredentials name vm
          )
        );
        LoadCredential = lib.mapAttrsToList (cred: secret: "${cred}:${config.age.secrets.${secret}.path}") (
          allCredentials name vm
        );
        ExecStop = powerdown;
        ExecStopPost = "+${ip} tuntap del ${tap name} mode tap";
        TimeoutStopSec = 120;

        # Kill the VM first
        OOMScoreAdjust = 500;
        IOWeight = 50;
        UMask = "0077";
        IPAddressDeny = "any";
        RestrictAddressFamilies = [ "AF_UNIX" ];
        DevicePolicy = "closed";
        DeviceAllow = [
          "/dev/kvm rw"
          "/dev/net/tun rw"
        ];
        CapabilityBoundingSet = "";
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectHome = true;
        ProtectSystem = "strict";
        ReadWritePaths = [ (stateDir name) ];
        InaccessiblePaths = [
          "-/run/postgresql"
          "-/run/dbus"
          "-/nix/var/nix/daemon-socket"
        ];
        ProtectProc = "invisible";
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectKernelLogs = true;
        ProtectControlGroups = true;
        ProtectClock = true;
        ProtectHostname = true;
        RestrictNamespaces = true;
        RestrictRealtime = true;
        RestrictSUIDSGID = true;
        LockPersonality = true;
        SystemCallArchitectures = "native";
      };
    };

  backupHost = lib.mkIf (backedUp != { }) {
    age.secrets = lib.mkMerge (
      lib.mapAttrsToList (name: _: {
        "vm-${name}-b2-env".file = secrets + "/vm-${name}-b2-env.age";
      }) backedUp
    );

    networking.firewall.interfaces = lib.mapAttrs' (
      name: _: lib.nameValuePair (tap name) { allowedTCPPorts = [ gatewayPort ]; }
    ) backedUp;

    systemd.services = lib.mkMerge (
      lib.mapAttrsToList (
        name: vm:
        let
          # The repository's contents are written by the VM, so read them as
          # nobody in particular, with bounds.
          repoJob = timeout: {
            path = [
              pkgs.restic
              pkgs.rclone
              pkgs.jq
            ];
            environment = {
              RCLONE_CONFIG = "/dev/null";
              RESTIC_REPOSITORY = "rclone:${backupRemote name}";
              RESTIC_PASSWORD_FILE = "%d/restic-password";
              RESTIC_CACHE_DIR = "/var/cache/vm-backup-${name}";
            };
            serviceConfig = {
              Type = "oneshot";
              DynamicUser = true;
              EnvironmentFile = backupSecret name "b2-env";
              LoadCredential = "restic-password:${backupSecret name "restic-password"}";
              CacheDirectory = "vm-backup-${name}";
              RuntimeDirectory = "vm-backup-${name}";
              MemoryMax = "2G";
              TimeoutStartSec = timeout;
            };
          };
          prom = "${config.monitoring.textfileDirectory}/vm-backup-${name}.prom";
          publishMetrics = pkgs.writeShellScript "vm-backup-${name}-publish" ''
            install -m 0644 /run/vm-backup-${name}/metrics.prom ${prom}.tmp
            mv -f ${prom}.tmp ${prom}
          '';
        in
        {
          "vm-backup-gateway-${name}" = {
            wantedBy = [ "vm-${name}.service" ];
            bindsTo = [ "vm-${name}.service" ];
            after = [ "vm-${name}.service" ];
            environment.RCLONE_CONFIG = "/dev/null";
            serviceConfig = {
              ExecStart = "${lib.getExe pkgs.rclone} serve restic --append-only --addr ${(net vm).hostAddr}:${toString gatewayPort} ${backupRemote name}";
              EnvironmentFile = backupSecret name "b2-env";
              DynamicUser = true;
              ProtectSystem = "strict";
              ProtectHome = true;
              PrivateTmp = true;
              MemoryMax = "1G";
              Restart = "on-failure";
              RestartSec = 10;
            };
          };
          "vm-backup-prune-${name}" = repoJob "6h" // {
            script = "restic forget --prune --keep-last 10 --keep-daily 7 --keep-weekly 4 --retry-lock 2h";
          };
          "vm-backup-check-${name}" = lib.recursiveUpdate (repoJob "15min") {
            serviceConfig.ExecStartPost = "+${publishMetrics}";
            script = ''
              set -euo pipefail
              latest=$(restic snapshots --latest 1 --json --no-lock | jq -r 'map(.time) | max // empty' || true)
              last=0
              if [ -n "$latest" ]; then last=$(date -d "$latest" +%s); fi
              bytes=$(rclone size --json ${backupRemote name} | jq .bytes)
              cat > "$RUNTIME_DIRECTORY/metrics.prom" <<EOF
              vm_backup_last_snapshot_timestamp_seconds{vm="${name}"} $last
              vm_backup_repo_bytes{vm="${name}"} $bytes
              EOF
            '';
          };
        }
      ) backedUp
    );

    systemd.timers = lib.mkMerge (
      lib.mapAttrsToList (name: _: {
        "vm-backup-check-${name}" = {
          wantedBy = [ "timers.target" ];
          timerConfig.OnCalendar = "hourly";
        };
        "vm-backup-prune-${name}" = {
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnCalendar = "Sun 04:30";
            Persistent = true;
          };
        };
      }) backedUp
    );

    services.prometheus.ruleFiles = [
      (pkgs.writeText "vm-backup-alerts.rules.yml" ''
        groups:
          - name: vm-backups
            rules:
              - alert: VmBackupStale
                expr: time() - vm_backup_last_snapshot_timestamp_seconds > 26 * 3600
                labels:
                  severity: critical
                annotations:
                  summary: "VM {{ $labels.vm }} has no backup newer than 26h"
              - alert: VmBackupRepoLarge
                expr: vm_backup_repo_bytes > 400e9
                labels:
                  severity: warning
                annotations:
                  summary: "VM {{ $labels.vm }} backups take {{ $value | humanize1024 }}B"
      '')
    ];
  };
in
{
  options.vms = lib.mkOption {
    type = lib.types.attrsOf (lib.types.submodule vmOptions);
    default = { };
  };

  config = lib.mkIf (cfg != { }) (
    lib.mkMerge [
      backupHost
      {
        users.users.vms = {
          isSystemUser = true;
          group = "kvm";
        };

        age.secrets = lib.mkMerge (
          [
            {
              vm-ssh-key = {
                file = secrets + "/vm-ssh-key.age";
                owner = "petrtsopa";
                mode = "0400";
              };
            }
          ]
          ++ lib.mapAttrsToList (
            name: vm:
            lib.mapAttrs' (_: secret: lib.nameValuePair secret { file = secrets + "/${secret}.age"; }) (
              allCredentials name vm
            )
          ) cfg
        );

        systemd.services = lib.mapAttrs' (name: vm: lib.nameValuePair "vm-${name}" (vmService name vm)) cfg;

        systemd.tmpfiles.rules = lib.mapAttrsToList (name: _: "d ${stateDir name} 0750 vms kvm -") cfg;

        # VMs may answer anyone and reach the internet,
        # but not anything on the host that is not exposed publicly.
        networking.nftables.tables.vms = {
          family = "inet";
          content = ''
            set conns {
              type ipv4_addr
              flags dynamic
              size 256
            }

            chain prerouting {
              type filter hook prerouting priority mangle; policy accept;
              iifname "vm-*" meta nfproto ipv6 drop
              ${forEachVm (name: vm: ''iifname "${tap name}" ip saddr != ${(net vm).vmAddr} drop'')}
              iifname "vm-*" ct state new add @conns { ip saddr ct count over 20000 } drop
            }

            chain forward {
              type filter hook forward priority filter; policy accept;
              # Containers in a VM sit on 1500-byte bridges behind its smaller
              # link; cap TCP segments both ways so none get dropped there.
              iifname "vm-*" tcp flags syn tcp option maxseg size > ${toString mss} tcp option maxseg size set ${toString mss}
              oifname "vm-*" tcp flags syn tcp option maxseg size > ${toString mss} tcp option maxseg size set ${toString mss}
              oifname "vm-*" ct status dnat accept
              oifname "vm-*" ct state established,related accept
              oifname "vm-*" drop
              iifname "vm-*" ct state established,related accept
              # Abuse from a VM leaves from this host's IP and could get it
              # blocklisted or suspended: no mail, and no connection floods.
              iifname "vm-*" tcp dport 25 reject
              iifname "vm-*" ct state new limit rate over 100/second burst 300 packets drop
              iifname "vm-*" oifname "${uplink}" ip daddr != { ${private} } accept
              iifname "vm-*" drop
            }

            chain output {
              type filter hook output priority filter; policy accept;
              oifname "vm-*" meta nfproto ipv6 drop
              # Backup gateways serve only their VM, not this host's own processes.
              ${forEachVm (
                name: vm:
                lib.optionalString vm.backup "ip daddr ${(net vm).hostAddr} tcp dport ${toString gatewayPort} reject"
              )}
            }
          '';
        };

        networking.nftables.tables.vms-nat = {
          family = "ip";
          content = ''
            chain prerouting {
              type nat hook prerouting priority dstnat; policy accept;
              ${forEachVm (
                name: vm:
                let
                  to = (net vm).vmAddr;
                in
                lib.concatStringsSep "\n" (
                  lib.optional (
                    vm.sshPort != null
                  ) "fib daddr type local tcp dport ${toString vm.sshPort} dnat to ${to}:22"
                  ++ lib.optional (
                    vm.publicTCP != [ ]
                  ) "fib daddr type local tcp dport { ${portSet vm.publicTCP} } dnat to ${to}"
                  ++ lib.optional (
                    vm.publicUDP != [ ]
                  ) "fib daddr type local udp dport { ${portSet vm.publicUDP} } dnat to ${to}"
                  ++ [
                    "fib daddr type local udp dport ${toString (net vm).mosh.from}-${toString (net vm).mosh.to} dnat to ${to}"
                  ]
                  ++ lib.optional (
                    vm.tailnetTCP != [ ]
                  ) ''iifname "tailscale0" fib daddr type local tcp dport { ${portSet vm.tailnetTCP} } dnat to ${to}''
                )
              )}
            }

            chain postrouting {
              type nat hook postrouting priority srcnat; policy accept;
              iifname "vm-*" oifname "${uplink}" masquerade
              iifname "vm-*" oifname "vm-*" masquerade
            }
          '';
        };

        programs.ssh.extraConfig = forEachVm (
          name: vm: ''
            Host ${name}
              HostName ${(net vm).vmAddr}
              User ${vm.sshUser}
              IdentityFile ${config.age.secrets.vm-ssh-key.path}
              IdentitiesOnly yes
              ForwardAgent no
              StrictHostKeyChecking no
              UserKnownHostsFile /dev/null
              LogLevel ERROR
          ''
        );
      }
    ]
  );
}
