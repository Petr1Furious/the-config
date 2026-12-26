{
  lib,
  pkgs,
  ...
}:

let
  repo = "git@github.com:Petr1Furious/potato-minigames.git";
  main = "/home/minecraft/minigames/main";
  buildHome = "/var/lib/potato-build";
  logDir = "/var/lib/potato-deploy";
  deployKey = "/run/potato-deploy/deploy-key";
  exp = import ./experimental.nix;

  userEnv = "DOCKER_HOST=${exp.dockerHost} XDG_RUNTIME_DIR=/run/user/${toString exp.uid}";
  targets = exp.servers;

  build = pkgs.writeShellApplication {
    name = "potato-build";
    runtimeInputs = with pkgs; [
      git
      openssh
      coreutils
      findutils
    ];
    text = ''
      branch=$1
      dir=${buildHome}/$branch
      export JAVA_HOME=${pkgs.temurin-bin-25}
      export GRADLE_USER_HOME=${buildHome}/.gradle
      export GIT_SSH_COMMAND="ssh -i ${deployKey} -o IdentitiesOnly=yes \
        -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=${buildHome}/known_hosts"
      if [ ! -d "$dir/.git" ]; then
        git clone --branch "$branch" ${repo} "$dir"
      fi
      cd "$dir"
      git fetch --prune origin "$branch"
      git checkout --force --detach "origin/$branch"
      git clean -fdx --exclude=.gradle
      echo "Building $branch at $(git log -1 --format='%h %s')"
      ./gradlew build --no-daemon --console=plain
    '';
  };

  install = pkgs.writeShellApplication {
    name = "potato-install";
    runtimeInputs = with pkgs; [
      coreutils
      findutils
      gnugrep
      gnused
      docker
    ];
    text = ''
      server=$1 jar=$2
      plugins=${exp.dir}/$server/plugins
      kept=${exp.dir}/jars/$server
      name=$(basename "$jar")
      stamp=$(date +%Y-%m-%d-%H%M%S)
      mkdir -p "$kept"
      cp "$jar" "$plugins/.$name.new"
      for old in "$plugins"/potato-minigames-*.jar; do
        [ -e "$old" ] || continue
        if [ "$(basename "$old")" = "$name" ]; then
          cp -p "$old" "$kept/$stamp-$(basename "$old")"
        else
          mv "$old" "$kept/$stamp-$(basename "$old")"
        fi
      done

      mv -f "$plugins/.$name.new" "$plugins/$name"
      [ "$(md5sum < "$jar")" = "$(md5sum < "$plugins/$name")" ] || { echo "jar copy does not match"; exit 1; }
      find "$kept" -name '*.jar' -printf '%T@ %p\n' | sort -n | head -n -10 | cut -d' ' -f2- | xargs -r rm --
      echo "Installed $name in $plugins; replaced jars are in $kept"
      # The server starts a new latest.log; the old one still gets the shutdown lines.
      log=${exp.dir}/$server/logs/latest.log
      before=$(stat -c %i "$log" 2>/dev/null || echo 0)
      docker restart "minigames-$server" >/dev/null
      for _ in $(seq 1 90); do
        if [ "$(stat -c %i "$log" 2>/dev/null || echo 0)" != "$before" ] && grep -aq 'Done (' "$log"; then
          grep -a 'PotatoMinigames' "$log" | sed 's/\x1b\[[0-9;]*m//g' | grep -iE 'enabl|error|exception' | tail -5
          echo "minigames-$server restarted."
          exit 0
        fi
        sleep 2
      done
      echo "minigames-$server did not finish starting within 3 minutes:"
      tail -n 30 "$log"
      exit 1
    '';
  };

  deployUnit =
    target:
    let
      branch = target;
    in
    lib.nameValuePair "potato-deploy-${target}" {
      description = "Build potato-minigames ${branch} and install it on ${target}";
      serviceConfig = {
        Type = "oneshot";
        ImportCredential = "potato-deploy-key";
      };
      path = with pkgs; [
        util-linux
        coreutils
        findutils
      ];
      script = ''
        exec > >(tee ${logDir}/${target}.log) 2>&1
        install -d /run/potato-deploy/${target}
        install -o potato-build -m 400 "$CREDENTIALS_DIRECTORY/potato-deploy-key" ${deployKey}
        trap 'rm -f ${deployKey}' EXIT
        runuser -u potato-build -- ${lib.getExe build} ${branch}
        jar=$(find ${buildHome}/${branch}/build/libs -type f -name 'potato-minigames-*.jar' | head -n 1)
        [ -n "$jar" ] || { echo "No jar was built"; exit 1; }
        staged=/run/potato-deploy/${target}/$(basename "$jar")
        runuser -u potato-build -- cat -- "$jar" > "$staged"
        chown ${exp.user} "$staged"
        runuser -u ${exp.user} -- env ${userEnv} ${lib.getExe install} ${target} "$staged"
        rm -f "$staged"
      '';
    };

  notCopied = [
    "logs"
    "crash-reports"
    "cache"
    "plugins-backup-*"
    "*.bak*"
    "whitelist.json"
    ".rcon-cli.*"
    "plugins/tgbridge*"
    "plugins/FancyHelper"
  ];

  receive = pkgs.writeShellApplication {
    name = "potato-refresh-receive";
    runtimeInputs = with pkgs; [
      coreutils
      gawk
      gnugrep
      gnused
      gnutar
      findutils
      jq
      rsync
      docker
    ];
    text = ''
      server=$1
      shift
      excludes=(${
        lib.escapeShellArgs (map (p: "--exclude=/${p}") notCopied)
      } '--exclude=/plugins/potato-minigames-*.jar')
      for path in "$@"; do excludes+=("--exclude=/''${path#/}"); done
      cd ${exp.dir}
      new=$(mktemp -d ".$server-refresh.XXXXXX")
      trap 'rm -rf "$new"' EXIT
      tar -xp -C "$new"

      # Lines that differ per server; kept from the server's own copy over main's.
      own=(server.properties '^motd='
        plugins/PotatoMinigames/config.yml '^\s*public-url:'
        plugins/voicechat/voicechat-server.properties '^port=')
      for ((i = 0; i < ''${#own[@]}; i += 2)); do
        file=''${own[i]} pattern=''${own[i + 1]}
        line=$(grep -m1 -E "$pattern" "$server/$file" 2>/dev/null || true)
        if [ -z "$line" ]; then
          echo "$server had no line matching $pattern in $file; it has main's, so set it."
          continue
        fi
        PAT=$pattern LINE=$line awk \
          '$0 ~ ENVIRON["PAT"] && !done { print ENVIRON["LINE"]; done = 1; next } { print }' \
          "$new/$file" > "$new/$file.new"
        mv "$new/$file.new" "$new/$file"
      done
      sed -i -e 's/^white-list=.*/white-list=true/' \
        -e 's/^enforce-whitelist=.*/enforce-whitelist=true/' "$new/server.properties"

      docker stop "minigames-$server" >/dev/null 2>&1 || true
      mkdir -p "$server"
      rsync -a --delete "''${excludes[@]}" "$new/" "$server/"
      if [ ! -e "$server/whitelist.json" ]; then
        jq '[.[] | {uuid, name}]' "$server/ops.json" > "$server/whitelist.json"
      fi
      if [ -z "$(find "$server/plugins" -maxdepth 1 -name 'potato-minigames-*.jar')" ]; then
        cp "$new"/plugins/potato-minigames-*.jar "$server/plugins/"
      fi
      docker compose up -d "$server"
      echo "Refreshed $server from main and started it."
    '';
  };

  refresh = pkgs.writeShellApplication {
    name = "potato-refresh";
    runtimeInputs = with pkgs; [
      coreutils
      gnused
      gnutar
      docker
      util-linux
    ];
    text = ''
      usage="usage: potato-refresh ${lib.concatStringsSep "|" targets} [--ignore <path in the server dir>]..."
      [ "$(id -u)" = 0 ] || { echo "run it with sudo"; exit 1; }
      case "''${1:-}" in
        ${lib.concatStringsSep " | " targets}) ;;
        *) echo "$usage"; exit 2 ;;
      esac
      server=$1
      shift
      ignored=()
      while [ $# -gt 0 ]; do
        case "$1" in
          --ignore) ignored+=("$2"); shift 2 ;;
          *) echo "$usage"; exit 2 ;;
        esac
      done
      cd /
      tmp=$(mktemp -d)
      trap 'rm -rf "$tmp"; docker exec minigames-main rcon-cli save-on >/dev/null' EXIT
      sed -E '/^(rcon\.password|management-server-secret)=/d' ${main}/server.properties > "$tmp/server.properties"
      docker exec minigames-main rcon-cli save-off >/dev/null
      docker exec minigames-main rcon-cli save-all flush >/dev/null
      # tar exits 1 when a file changes while it is read, which a running server's do.
      { tar -c --anchored --wildcards --no-wildcards-match-slash \
          ${lib.escapeShellArgs (map (p: "--exclude=./${p}") (notCopied ++ [ "server.properties" ]))} \
          -C ${main} . -C "$tmp" server.properties || [ $? = 1 ]; } |
        runuser -u ${exp.user} -- env -i HOME=${exp.home} ${userEnv} \
          ${lib.getExe receive} "$server" "''${ignored[@]}"
    '';
  };

  client = pkgs.writeShellApplication {
    name = "potato-deploy";
    runtimeInputs = [ pkgs.systemd ];
    text = ''
      case "''${1:-}" in
        ${lib.concatStringsSep " | " targets}) ;;
        *) echo "usage: potato-deploy ${lib.concatStringsSep "|" targets}"; exit 2 ;;
      esac
      status=0
      systemctl start --wait "potato-deploy-$1.service" || status=$?
      cat ${logDir}/"$1".log
      exit "$status"
    '';
  };
in
{
  users.users.potato-build = {
    isSystemUser = true;
    group = "potato-build";
    home = buildHome;
    createHome = true;
  };
  users.groups.potato-build = { };

  users.users.potato-runner = {
    isSystemUser = true;
    group = "potato-runner";
  };
  users.groups.potato-runner = { };

  systemd.tmpfiles.rules = [ "d ${logDir} 0750 root potato-runner -" ];

  environment.systemPackages = [
    refresh
    client
  ];

  systemd.services = lib.listToAttrs (map deployUnit targets) // {
    github-runner-potato-minigames.serviceConfig.ImportCredential = "potato-runner-token";
  };

  services.github-runners.potato-minigames = {
    enable = true;
    url = "https://github.com/Petr1Furious/potato-minigames";
    tokenFile = "/run/credentials/github-runner-potato-minigames.service/potato-runner-token";
    name = "potato-server";
    extraLabels = [ "potato-deploy" ];
    user = "potato-runner";
    replace = true;
    extraPackages = [ client ];
  };

  security.polkit.enable = true;
  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      if (action.id == "org.freedesktop.systemd1.manage-units" && subject.user == "potato-runner"
          && action.lookup("verb") == "start"
          && ${
            builtins.toJSON (map (t: "potato-deploy-${t}.service") targets)
          }.indexOf(action.lookup("unit")) >= 0) {
        return polkit.Result.YES;
      }
    });
  '';
}
