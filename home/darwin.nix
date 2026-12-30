{
  lib,
  pkgs,
  inputs,
  ...
}:

lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
  home.packages = with pkgs; [
    (writeShellScriptBin "timeout" ''
      exec ${coreutils}/bin/timeout "$@"
    '')
    (writeShellScriptBin "airdrop" ''
      case "$1" in
        on) mode=Everyone ;;
        off) mode=Off ;;
        *) echo "usage: airdrop on|off" >&2; exit 1 ;;
      esac
      /usr/bin/defaults write com.apple.sharingd DiscoverableMode "$mode"
      /usr/bin/killall sharingd
    '')
    (writeShellScriptBin "handoff" ''
      case "$1" in
        on) allowed=true ;;
        off) allowed=false ;;
        *) echo "usage: handoff on|off" >&2; exit 1 ;;
      esac
      for key in ActivityAdvertisingAllowed ActivityReceivingAllowed; do
        /usr/bin/defaults -currentHost write com.apple.coreservices.useractivityd "$key" -bool "$allowed"
      done
      /usr/bin/killall useractivityd
    '')
    ghostscript
    gh
    inputs.agenix.packages.${pkgs.stdenv.hostPlatform.system}.default
  ];

  # nixpkgs' claude wrapper finds CAs only via NIX_SSL_CERT_FILE, which the T3
  # Code app doesn't copy from the login shell (it copies this one), so its
  # Claude sessions failed TLS with UNABLE_TO_GET_ISSUER_CERT_LOCALLY.
  home.sessionVariables.NODE_EXTRA_CA_CERTS = "/etc/ssl/certs/ca-certificates.crt";

  programs.ghostty = {
    enable = true;
    package = pkgs.ghostty-bin;
    enableZshIntegration = true;

    settings = {
      keybind = [
        "ctrl+shift+p=text:mosh potato-server\\n"
        "ctrl+shift+alt+p=text:mosh --server='NO_TMUX=1 mosh-server' potato-server\\n"
        "ctrl+shift+m=text:mosh mc\\n"
        "ctrl+shift+h=text:mosh home-server\\n"
      ];
      shell-integration-features = "cursor,sudo,ssh-env,ssh-terminfo";
    };
  };
}
