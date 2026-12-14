{
  config,
  inputs,
  pkgs,
  ...
}:

{
  imports = [
    inputs.agenix.homeManagerModules.default
    ../default.nix
    ../claude.nix
    ../darwin.nix
  ];

  home.packages = with pkgs; [
    autorestic
    # TODO: remove once upstream fixes it
    (mitmproxy.overridePythonAttrs (old: {
      disabledTests = (old.disabledTests or [ ]) ++ [ "test_emudhra" ];
    }))
    mpv
    rclone
    restic
    texliveFull
    zstd
    (writeShellScriptBin "gtar" ''
      exec ${gnutar}/bin/tar "$@"
    '')
  ];

  programs.neovim.plugins = [
    {
      plugin = pkgs.vimPlugins.vimtex;
      type = "lua";
      config = ''vim.g.vimtex_view_method = "skim"'';
    }
  ];

  age.secrets = {
    claude-grafana-mcp-token.file = ../../secrets/claude-grafana-mcp-token.age;
    llm-api-key = {
      file = ../../secrets/llm-api-key.age;
      path = "${config.home.homeDirectory}/.config/opencode/llm-api-key";
    };
  };

  claude.grafanaTokenFile = config.age.secrets.claude-grafana-mcp-token.path;

  programs.opencode = {
    enable = true;
    settings = {
      model = "home/qwen4";
      providers.home = {
        name = "home-server";
        package = "@opencode/ai/providers/openai-compatible";
        settings = {
          baseURL = "https://llm.petr1furious.me/v1";
          apiKey = "{file:${config.age.secrets.llm-api-key.path}}";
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

  programs.git.settings.user = {
    name = "Petr Tsopa";
    email = "petrtsopa03@gmail.com";
  };
}
