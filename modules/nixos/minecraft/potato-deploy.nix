{
  config,
  lib,
  pkgs,
  secrets,
  ...
}:

let
  repo = "git@github.com:Petr1Furious/potato-minigames.git";
  minigames = "/home/minecraft/minigames";
  buildHome = "/var/lib/potato-build";
  logDir = "/var/lib/potato-deploy";
  minecraftUid = toString config.users.users.minecraft.uid;
  dockerEnv = "DOCKER_HOST=unix:///run/user/${minecraftUid}/docker.sock XDG_RUNTIME_DIR=/run/user/${minecraftUid}";

  targets = {
    prod = {
      branch = "master";
      server = "main";
      container = "minigames-main";
      restart = false;
    };
    dev = {
      branch = "dev";
      server = "dev";
      container = "minigames-dev";
      restart = true;
    };
  };

  build = pkgs.writeShellApplication {
    name = "potato-build";
    runtimeInputs = with pkgs; [
      git
      openssh
      coreutils
      findutils
      passt
    ];
    text = ''
      branch=$1
      dir=${buildHome}/$branch
      export JAVA_HOME=${pkgs.temurin-bin-25}
      export GRADLE_USER_HOME=${buildHome}/.gradle
      export GIT_SSH_COMMAND="ssh -i ${config.age.secrets.potato-deploy-key.path} -o IdentitiesOnly=yes \
        -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=${buildHome}/known_hosts"
      if [ ! -d "$dir/.git" ]; then
        git clone --branch "$branch" ${repo} "$dir"
      fi
      cd "$dir"
      git fetch --prune origin "$branch"
      git checkout --force --detach "origin/$branch"
      git clean -fdx --exclude=.gradle
      echo "Building $branch at $(git log -1 --format='%h %s')"
      # untrustedEgress rejects local ports, and Gradle reaches its build daemon over one, so the
      # build gets its own network namespace; its outside traffic still leaves as potato-build.
      pasta --config-net --quiet --no-map-gw -- ./gradlew build --no-daemon --console=plain
    '';
  };

  install = pkgs.writeShellApplication {
    name = "potato-install";
    runtimeInputs = with pkgs; [
      coreutils
      findutils
      gnugrep
      docker
    ];
    text = ''
      target=$1 server=$2 container=$3 restart=$4 jar=$5
      plugins=${minigames}/$server/plugins
      kept=${minigames}/jars/$target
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
      if [ "$restart" != true ]; then
        echo "Staged; the server will load the plugin on the next restart"
        exit 0
      fi
      # The server starts a new latest.log; the old one still gets the shutdown lines.
      log=${minigames}/$server/logs/latest.log
      before=$(stat -c %i "$log" 2>/dev/null || echo 0)
      docker restart "$container" >/dev/null
      for _ in $(seq 1 90); do
        if [ "$(stat -c %i "$log" 2>/dev/null || echo 0)" != "$before" ] && grep -aq 'Done (' "$log"; then
          grep -a 'PotatoMinigames' "$log" | sed 's/\x1b\[[0-9;]*m//g' | grep -iE 'enabl|error|exception' | tail -5
          echo "$container restarted."
          exit 0
        fi
        sleep 2
      done
      echo "$container did not finish starting within 3 minutes:"
      tail -n 30 "$log"
      exit 1
    '';
  };

  deployUnit =
    target: t:
    lib.nameValuePair "potato-deploy-${target}" {
      description = "Build potato-minigames ${t.branch} and install it on ${t.server}";
      serviceConfig.Type = "oneshot";
      path = with pkgs; [
        util-linux
        coreutils
        findutils
      ];
      script = ''
        exec > >(tee ${logDir}/${target}.log) 2>&1
        runuser -u potato-build -- ${lib.getExe build} ${t.branch}
        jar=$(find ${buildHome}/${t.branch}/build/libs -type f -name 'potato-minigames-*.jar' | head -n 1)
        [ -n "$jar" ] || { echo "No jar was built"; exit 1; }
        staged=/run/potato-deploy/${target}/$(basename "$jar")
        install -d /run/potato-deploy/${target}
        runuser -u potato-build -- cat -- "$jar" > "$staged"
        chown minecraft "$staged"
        runuser -u minecraft -- env ${dockerEnv} ${lib.getExe install} \
          ${target} ${t.server} ${t.container} ${lib.boolToString t.restart} "$staged"
        rm -f "$staged"
      '';
    };

  # Copies main to dev (worlds, plugins, configs), keeping dev's own plugin jar, whitelist and
  # server.properties tweaks. Main only pauses saving while it is copied.
  devRefresh = pkgs.writeShellApplication {
    name = "potato-dev-refresh";
    runtimeInputs = with pkgs; [
      coreutils
      gnused
      findutils
      jq
      rsync
      docker
      util-linux
    ];
    text = ''
      if [ "$(id -u)" = 0 ]; then
        exec runuser -u minecraft -- env ${dockerEnv} "$0" "$@"
      fi
      excludes=(--exclude=/logs/ --exclude=/crash-reports/ --exclude=/cache/ --exclude='/plugins-backup-*/'
        --exclude='/*.bak*' --exclude='/plugins/potato-minigames-*.jar' --exclude='/plugins/tgbridge*'
        --exclude=/whitelist.json)
      while [ $# -gt 0 ]; do
        case "$1" in
          --ignore) excludes+=("--exclude=/''${2#/}"); shift 2 ;;
          *) echo "usage: potato-dev-refresh [--ignore <path in the server dir>]..."; exit 2 ;;
        esac
      done
      main=${minigames}/main dev=${minigames}/dev
      docker stop minigames-dev >/dev/null 2>&1 || true
      trap 'docker exec minigames-main rcon-cli save-on >/dev/null' EXIT
      docker exec minigames-main rcon-cli save-off >/dev/null
      docker exec minigames-main rcon-cli save-all flush >/dev/null
      mkdir -p "$dev"
      rsync -a --delete "''${excludes[@]}" "$main/" "$dev/"
      docker exec minigames-main rcon-cli save-on >/dev/null
      trap - EXIT
      sed -i -e 's/^motd=.*/motd=Minigames DEV/' -e 's/^white-list=.*/white-list=true/' \
        -e 's/^enforce-whitelist=.*/enforce-whitelist=true/' "$dev/server.properties"
      if [ ! -e "$dev/whitelist.json" ]; then
        jq '[.[] | {uuid, name}]' "$dev/ops.json" > "$dev/whitelist.json"
      fi
      if [ -z "$(find "$dev/plugins" -maxdepth 1 -name 'potato-minigames-*.jar')" ]; then
        cp "$main"/plugins/potato-minigames-*.jar "$dev/plugins/"
      fi
      docker compose -f ${minigames}/docker-compose.yml up -d dev
      echo "Refreshed dev from main and started it."
    '';
  };

  client = pkgs.writeShellApplication {
    name = "potato-deploy";
    runtimeInputs = [ pkgs.systemd ];
    text = ''
      case "''${1:-}" in
        prod | dev) ;;
        *) echo "usage: potato-deploy prod|dev"; exit 2 ;;
      esac
      status=0
      systemctl start --wait "potato-deploy-$1.service" || status=$?
      cat ${logDir}/"$1".log
      exit "$status"
    '';
  };
in
{
  age.secrets.potato-deploy-key = {
    file = secrets + "/potato-deploy-key.age";
    owner = "potato-build";
    mode = "0400";
  };
  age.secrets.potato-runner-token.file = secrets + "/potato-runner-token.age";

  untrustedEgress.uids = [
    (toString config.users.users.potato-build.uid)
    (toString config.users.users.potato-runner.uid)
  ];

  users.users.potato-build = {
    isSystemUser = true;
    uid = 984;
    group = "potato-build";
    home = buildHome;
    createHome = true;
  };
  users.groups.potato-build = { };

  users.users.potato-runner = {
    isSystemUser = true;
    uid = 983;
    group = "potato-runner";
  };
  users.groups.potato-runner = { };

  systemd.tmpfiles.rules = [ "d ${logDir} 0750 root potato-runner -" ];

  environment.systemPackages = [ devRefresh ];

  systemd.services = lib.mapAttrs' deployUnit targets;

  services.github-runners.potato-minigames = {
    enable = true;
    url = "https://github.com/Petr1Furious/potato-minigames";
    tokenFile = config.age.secrets.potato-runner-token.path;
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
          && ["potato-deploy-prod.service", "potato-deploy-dev.service"].indexOf(action.lookup("unit")) >= 0) {
        return polkit.Result.YES;
      }
    });
  '';
}
