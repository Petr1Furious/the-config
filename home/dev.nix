{ pkgs, pkgs-unstable, ... }:

{
  home.packages = with pkgs; [
    manix
    nix-tree
    nixfmt
    nodejs_26
    tree-sitter
    uv
  ];

  programs.codex = {
    enable = true;
    package = pkgs-unstable.codex;
  };
}
