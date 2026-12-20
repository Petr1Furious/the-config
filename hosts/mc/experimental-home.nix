{ pkgs, lib, ... }:

let
  p = import ./experimental.nix;
in
{
  imports = [ ../../home/profiles/vm.nix ];

  home.username = p.user;
  home.homeDirectory = p.home;
  home.sessionVariables.DOCKER_HOST = p.dockerHost;
  home.packages = [ (lib.hiPrio (import ./mosh.nix { inherit pkgs lib; })) ];
}
