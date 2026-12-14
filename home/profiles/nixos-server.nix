{ pkgs, ... }:

{
  imports = [
    ../default.nix
    ../claude.nix
    ../linux.nix
    ../opencode.nix
  ];

  home.packages = with pkgs; [
    autorestic
    gcc
    gh
    pciutils
    rclone
    restic
  ];

  programs.git.settings.user = {
    name = "Petr Tsopa";
    email = "petrtsopa03@gmail.com";
  };

  shell.autoAttachTmux = true;
}
