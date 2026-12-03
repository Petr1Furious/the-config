{ pkgs, pkgs-unstable, ... }:

{
  home.packages = with pkgs; [
    manix
    nil
    nix-tree
    nixd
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
