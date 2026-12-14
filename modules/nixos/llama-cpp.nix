{
  config,
  lib,
  pkgs-unstable,
  secrets,
  ...
}:
let
  port = 8080;
in
{
  options.llama-cpp.host = lib.mkOption {
    type = lib.types.str;
  };

  config = {
    age.secrets.llm-api-key.file = secrets + "/llm-api-key.age";

    systemd.services.llama-cpp.serviceConfig.LoadCredential = [
      "api-key:${config.age.secrets.llm-api-key.path}"
    ];

    services.llama-cpp = {
      enable = true;
      package = pkgs-unstable.llama-cpp.override { cudaSupport = true; };
      settings = {
        inherit port;
        hf-repo = "unsloth/Qwen4-35B-A3B-GGUF:UD-Q5_K_XL";
        alias = "qwen4";
        api-key-file = "%d/api-key";
        ctx-size = 262144;
        cache-type-k = "q8_0";
        cache-type-v = "q8_0";
        flash-attn = "on";
        parallel = 1;
        batch-size = 1024;
        ubatch-size = 1024;
        spec-type = "draft-mtp";
        spec-draft-n-max = 2;
        temp = 1.0;
        top-p = 0.95;
        top-k = 20;
        min-p = 0.0;
      };
    };

    nix.settings = {
      substituters = [ "https://cache.nixos-cuda.org" ];
      trusted-public-keys = [ "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M=" ];
    };

    caddy.proxies = [
      {
        host = config.llama-cpp.host;
        target = "http://127.0.0.1:${toString port}";
        tailscaleOnly = true;
      }
    ];
  };
}
