{
  config,
  lib,
  pkgs,
  ...
}:

{
  options.shell.autoAttachTmux = lib.mkEnableOption "automatic tmux attachment for SSH sessions";

  config = {
    programs.tmux = {
      enable = true;
      baseIndex = 1;
      clock24 = true;
      historyLimit = 50000;
      keyMode = "vi";
      mouse = true;
      prefix = "`";
      terminal = "tmux-256color";
      plugins = [ pkgs.tmuxPlugins.sensible ];
      extraConfig = ''
        set -s set-clipboard on
        # mosh only forwards OSC 52 with an explicit "c" selection; tmux sends an
        # empty one. %p1%.0s must stay: without it tparm drops the whole sequence.
        set -as terminal-overrides ',xterm*:Ms=\E]52;c%p1%.0s;%p2%s\7'
        set -g renumber-windows on
        setw -g pane-base-index 1
        set -g extended-keys always
      '';
    };

    programs.zsh.initContent = lib.mkIf config.shell.autoAttachTmux (
      lib.mkBefore ''
        if [[ -o interactive && -n "$SSH_TTY" && -z "$TMUX" && -z "$NO_TMUX" && -z "$ZED_TERM" ]]; then
          exec ${lib.getExe pkgs.tmux} new-session -A -s main
        fi
      ''
    );
  };
}
