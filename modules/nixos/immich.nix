{
  config,
  pkgs-unstable,
  ...
}:

let
  hostName = "immich.petr1furious.me";
in
{
  services.immich = {
    enable = true;
    mediaLocation = "/srv/immich";
    settings = {
      server.externalDomain = "https://${hostName}";
      passkey.domain = "https://${hostName}";
      machineLearning = {
        clip.modelName = "ViT-B-16-SigLIP2__webli";
        ocr.modelName = "ESLAV__PP-OCRv5_mobile";
      };
      ffmpeg = {
        accel = "disabled";
        preset = "medium";
      };
    };
    package = pkgs-unstable.immich.overrideAttrs (old: {
      passthru = old.passthru // {
        # nixpkgs builds onnxruntime with OpenVINO, which immich-ml prefers over
        # the CPU provider, but it fails to convert the OCR recognition model.
        machine-learning = old.passthru.machine-learning.overridePythonAttrs (ml: {
          postPatch = ml.postPatch + ''
            sed -i '/"OpenVINOExecutionProvider",/d' immich_ml/models/constants.py
          '';
          disabledTests = (ml.disabledTests or [ ]) ++ [ "test_sets_openvino_provider_if_available" ];
        });
      };
    });
  };

  caddy.proxies = [
    {
      host = hostName;
      target = "http://localhost:${toString config.services.immich.port}";
    }
  ];

  backup.locations.immich = {
    from = [
      "/srv/immich"
    ];
  };
}
