{
  # The guest's own config is nixosConfigurations.mc
  vms.mc = {
    index = 1;
    memGB = 32;
    # Spare ports only, until the servers move in.
    publicTCP = [ 25574 ];
    publicUDP = [ 25574 ];
    tailnetTCP = [ 25629 ];
    sshPort = 2223;
    sshUser = "minecraft";
    backup = true;
  };
}
