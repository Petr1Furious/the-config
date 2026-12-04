{
  lib,
  pkgs,
  inputs,
  ...
}:

{
  imports = [
    ../common/nix.nix
    ./tailscale.nix
    inputs.agenix.nixosModules.default
  ];

  i18n.defaultLocale = lib.mkDefault "en_US.UTF-8";

  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      AcceptEnv = [ "NO_TMUX" ];
    };
  };

  programs.mosh.enable = true;

  services.fail2ban = {
    enable = true;
    ignoreIP = [ "100.64.0.0/10" ];
    # The upstream filter also matches _COMM=sshd, which any local user can
    # forge by naming a binary sshd, and so get arbitrary IPs banned.
    jails.sshd.settings.journalmatch = "_SYSTEMD_UNIT=sshd.service";
  };

  security.sudo.wheelNeedsPassword = false;

  programs.zsh = {
    enable = true;
    enableGlobalCompInit = false;
  };

  users.users.petrtsopa = {
    isNormalUser = true;
    extraGroups = [
      "wheel"
      "docker"
    ];
    shell = pkgs.zsh;
    openssh.authorizedKeys.keys = (import ../../keys.nix).owner;
  };

  environment.systemPackages = with pkgs; [
    vim
    git
    ghostty.terminfo
    inputs.agenix.packages.${pkgs.stdenv.hostPlatform.system}.default
  ];

  programs.nix-ld.enable = true;
}
