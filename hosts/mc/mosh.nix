{ pkgs, lib }:

let
  net = import ../../modules/nixos/vms/net.nix lib 1;
in
# Only net.mosh's ports reach this VM, so default mosh-server to them
pkgs.symlinkJoin {
  name = "mosh-vm";
  paths = [ pkgs.mosh ];
  postBuild = ''
    rm $out/bin/mosh-server
    cat > $out/bin/mosh-server <<'EOF'
    #!${pkgs.runtimeShell}
    if [ "$1" = new ] && ! printf '%s\n' "$@" | grep -q '^-p'; then
      shift
      set -- new -p ${toString net.mosh.from}:${toString net.mosh.to} "$@"
    fi
    exec ${pkgs.mosh}/bin/mosh-server "$@"
    EOF
    chmod +x $out/bin/mosh-server
  '';
}
