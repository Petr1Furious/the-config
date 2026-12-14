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
    ../opencode.nix
  ];

  home.packages = with pkgs; [
    autorestic
    mitmproxy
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

  opencode.apiKeyFile = config.age.secrets.llm-api-key.path;

  programs.git.settings.user = {
    name = "Petr Tsopa";
    email = "petrtsopa03@gmail.com";
  };
}
