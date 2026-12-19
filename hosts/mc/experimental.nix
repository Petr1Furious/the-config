# port ranges: public TCP 25570-25574, tailnet 25620-25629
rec {
  user = "experimental";
  uid = 1001;
  home = "/home/experimental";
  dir = "${home}/minigames";
  dockerHost = "unix:///run/user/${toString uid}/docker.sock";

  keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIImGFfnNA/JEKXnqsZNE+/fw4Zu0i/MDuYuBToM6V3ef tiom4eg@tiom4eg"
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIE2x8OEu6Sub3stFKaiM8UA6YDBz7+HNRlc3thIzxYPL leras@lerasimus-msi"
  ];

  servers = [
    "dev"
    "experimental"
  ];
}
