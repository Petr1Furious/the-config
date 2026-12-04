{ ... }:

{
  imports = [
    ../default.nix
    ../linux.nix
  ];

  programs.atuin.settings = {
    auto_sync = false;
  };
}
