let
  admin = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJYb7/Z36wmmKSdZ9RCvMtyb2LB5RATwNJFwftJ56VFz personal-macbook-2026-08";
  potato_server = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIB7QqJdfyLezSONjaWNB8meN9U2mmDeR/HZuvWsjAT10";
  home_server = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFu0hmSgRB/X46yemDNfwldqQKWU1fkorCI94qokIpUW";

  publicKeys = [
    admin
    potato_server
    home_server
  ];

  files = [
    "restic-key.age"
    "rclone-config.age"
    "vaultwarden-admin-token.age"
    "tgauth-key.age"
    "tgauth-env.age"
    "nextcloud-admin-password.age"
    "cleanup-script.age"
    "htpasswd-admin.age"
    "grafana-secret-key.age"
    "airvpn-wg.age"
    "backblaze-b2-autorestic-env.age"
    "tailscale-authkey.age"
    "tailscale-browser-authkey.age"
    "cloudflare-dns-token.age"
    "telegram-bot-token.age"
    "claude-grafana-mcp-token.age"
    "htpasswd.age"
    "meowconnect-env.age"
    "pihole-env.age"
    "vm-ssh-key.age"
    "vm-mc-b2-env.age"
    "vm-mc-restic-password.age"
    "potato-deploy-key.age"
    "potato-runner-token.age"
    "grafana-topmatch-db.age"
  ];
in
builtins.listToAttrs (
  map (name: {
    name = "secrets/${name}";
    value.publicKeys = publicKeys;
  }) files
)
