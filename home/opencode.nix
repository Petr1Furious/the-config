{ config, lib, ... }:

{
  options.opencode.apiKeyFile = lib.mkOption {
    type = lib.types.path;
  };

  config.programs.opencode = {
    enable = true;
    settings = {
      model = "home/qwen4";
      providers.home = {
        name = "home-server";
        package = "@opencode/ai/providers/openai-compatible";
        settings = {
          baseURL = "https://llm.petr1furious.me/v1";
          apiKey = "{file:${config.opencode.apiKeyFile}}";
        };
        models.qwen4 = {
          name = "Qwen4 35B A3B";
          capabilities = {
            tools = true;
            input = [
              "text"
              "image"
            ];
            output = [ "text" ];
          };
          limit = {
            context = 262144;
            output = 32768;
          };
        };
      };
      agents.title.model = "home/qwen4";
      policies = [
        {
          action = "provider.use";
          resource = "*";
          effect = "deny";
        }
        {
          action = "provider.use";
          resource = "home";
          effect = "allow";
        }
      ];
    };
  };
}
