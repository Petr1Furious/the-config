{
  config,
  inputs,
  lib,
  pkgs,
  pkgs-unstable,
  ...
}:

let
  eza = lib.getExe pkgs.eza;
  rsync = lib.getExe pkgs.rsync;
in
{
  programs.atuin = {
    enable = true;
    # All clients must share a version: newer ones write history records older
    # ones fail to decode.
    package = pkgs-unstable.atuin;
    daemon.enable = true;
    settings = {
      enter_accept = true;
      search_mode = "fulltext";
      sync_address = "https://atuin.petr1furious.me";
      threads.enabled = true;
    };
  };

  programs.bat.enable = true;

  programs.eza.enable = true;

  programs.zoxide.enable = true;

  programs.zsh = {
    enable = true;
    dotDir = "${config.xdg.configHome}/zsh";

    autocd = true;
    enableCompletion = true;
    completionInit = ''
      autoload -Uz compinit
      zdump="''${ZDOTDIR:-$HOME}/.zcompdump-''${ZSH_VERSION}"
      sig="''${(j: :)''${fpath:A}}"
      if [[ -f "$zdump" && -r "$zdump.sig" && "$(<$zdump.sig)" == "$sig" ]]; then
        compinit -C -d "$zdump"          # trusted cache: no audit, no rescan
      else
        compinit -u -d "$zdump"          # refresh; -u = use all dirs, never prompt or drop any
        print -r -- "$sig" >| "$zdump.sig"
      fi
      # Compile the dump to bytecode so loading it stays fast.
      if [[ -s "$zdump" && ( ! -s "$zdump.zwc" || "$zdump" -nt "$zdump.zwc" ) ]]; then
        zcompile "$zdump"
      fi
      unset zdump sig
    '';
    syntaxHighlighting.enable = true;
    autosuggestion.enable = true;
    history = {
      path = "${config.xdg.dataHome}/zsh/history";
      extended = true;
      save = 0;
      share = false;
    };

    plugins = [
      {
        name = "omz-urlfunctions";
        src = ./omz-urlfunctions;
        file = "omz-urlfunctions.zsh";
      }
    ]
    ++ (builtins.map
      (name: {
        name = "omz-lib-${name}";
        src = pkgs.oh-my-zsh;
        file = "share/oh-my-zsh/lib/${name}.zsh";
      })
      [
        "clipboard"
        "compfix"
        "completion"
        "git"
        "key-bindings"
        "termsupport"
      ]
    )
    ++ (builtins.map
      (name: {
        name = "omz-plugin-${name}";
        src = pkgs.oh-my-zsh;
        file = "share/oh-my-zsh/plugins/${name}/${name}.plugin.zsh";
      })
      [
        "git"
        "sudo"
      ]
    )
    ++ [
      {
        name = "powerlevel10k";
        # TODO: remove once fixed in nixpkgs
        src = inputs.nixpkgs.legacyPackages.${pkgs.stdenv.hostPlatform.system}.zsh-powerlevel10k;
        file = "share/zsh-powerlevel10k/powerlevel10k.zsh-theme";
      }
      {
        name = "powerlevel10k-config";
        src = ./p10k;
        file = "p10k.zsh";
      }
    ];

    shellAliases =
      let
        ls = "${eza} --group-directories-first -ag --icons always";
        ll = "${ls} -l";
        lt = "${ls} --tree --level=2";
        # --info=progress2 only reports a meaningful total once the whole file
        # list is built, which --no-inc-recursive forces up front.
        rsl = "${rsync} -ahH --partial --info=progress2 --no-inc-recursive";
        rsy = "${rsl} -z";
      in
      {
        dco = "docker compose";
        e = "$EDITOR";
        se = "sudoedit";
        ls = ls;
        ll = ll;
        lt = lt;
        sls = "sudo ${ls}";
        sll = "sudo ${ll}";
        slt = "sudo ${lt}";
        rsl = rsl;
        rsy = rsy;
      };

    shellGlobalAliases = {
      "..." = "../..";
      "...." = "../../..";
      "....." = "../../../..";
    };

    initContent = lib.mkMerge [
      (lib.mkOrder 505 ''
        if [[ -r "''${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-''${(%):-%n}.zsh" ]]; then
          source "''${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-''${(%):-%n}.zsh"
        fi
      '')

      (lib.mkAfter ''
          zstyle ':completion:*' rehash true

        # Home Manager's strategy option doesn't accept "atuin", and atuin's
        # init only prepends itself, leaving the plugin's default history fallback.
        ZSH_AUTOSUGGEST_STRATEGY=(atuin)

        function take() {
          mkdir -p -- "$1" && cd -- "$1"
        }

        function nix-root() {
          local target
          target="$(readlink "$(command -v "$1")")"
          print -r -- "''${target:h:h}"
        }

        function clear-scrollback() {
          printf '\033[H\033[2J\033[3J'
          zle .reset-prompt
        }

        zle -N clear-scrollback
        bindkey '^L' clear-scrollback
      '')
    ];
  };
}
