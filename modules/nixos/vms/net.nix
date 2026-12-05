lib: index: rec {
  hostAddr = "10.98.${toString index}.1";
  vmAddr = "10.98.${toString index}.2";
  mac = "02:00:0a:62:${lib.fixedWidthString 2 "0" (lib.toHexString index)}:02";
  mtu = 1420; # wg-relay's, so relayed clients never need fragmentation
  gatewayPort = 8000;
  backupRepo = "rest:http://${hostAddr}:${toString gatewayPort}/";
  mosh = rec {
    from = 61000 + index * 50;
    to = from + 49;
  };
}
