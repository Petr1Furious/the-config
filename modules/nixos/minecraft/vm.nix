{ config, lib, ... }:

let
  vm = "http://${(import ../vms/net.nix lib config.vms.mc.index).vmAddr}";
in
{
  # The guest's own config is nixosConfigurations.mc
  vms.mc = {
    index = 1;
    memGB = 32;
    publicTCP = [ "25565-25574" ];
    publicUDP = [ "24454-24463" ];
    tailnetTCP = [ "25590-25629" ];
    sshPort = 2223;
    sshUser = "minecraft";
    backup = true;
    credentials = {
      potato-runner-token = "potato-runner-token";
      potato-deploy-key = "potato-deploy-key";
    };
  };

  caddy.proxies = [
    {
      host = "mmap.hseminecraft.ru";
      target = "${vm}:8101";
    }
    {
      host = "metro.hseminecraft.ru";
      target = "${vm}:3876";
    }
    {
      host = "map.hseminecraft.ru";
      target = "${vm}:8100";
    }
    {
      host = "upload.hseminecraft.ru";
      target = "${vm}:8517";
    }
    {
      host = "mc.petr1furious.me";
      target = "${vm}:8001";
    }
    {
      host = "mc-dev.petr1furious.me";
      target = "${vm}:8002";
    }
    {
      host = "hseminecraft.ru";
      target = "${vm}:8001";
    }
  ];
}
