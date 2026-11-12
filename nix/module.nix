{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib)
    mkEnableOption
    mkIf
    mkOption
    optionals
    types
    ;

  cfg = config.services.tubo;

  defaultPasswordFile = "${cfg.dataDir}/db-password";
  passwordFile =
    if cfg.database.passwordFile != null then cfg.database.passwordFile else defaultPasswordFile;
  needsGeneratedPassword = cfg.database.createLocally && cfg.database.passwordFile == null;

  dbHost = if cfg.database.createLocally then "127.0.0.1" else cfg.database.host;

  hardened = {
    NoNewPrivileges = true;
    PrivateTmp = true;
    PrivateDevices = true;
    ProtectSystem = "strict";
    ProtectHome = true;
    ProtectClock = true;
    ProtectControlGroups = true;
    ProtectHostname = true;
    ProtectKernelLogs = true;
    ProtectKernelModules = true;
    ProtectKernelTunables = true;
    ProtectProc = "invisible";
    RestrictRealtime = true;
    RestrictSUIDSGID = true;
    RemoveIPC = true;
    LockPersonality = true;
  };
in
{
  options.services.tubo = {
    enable = mkEnableOption "Tubo, a streaming front-end for the web";

    backendPackage = mkOption {
      type = types.package;
      description = "The Tubo backend package (from this flake's `packages.backend`).";
    };

    frontendPackage = mkOption {
      type = types.package;
      description = "The Tubo frontend package (from this flake's `packages.frontend`).";
    };

    bgHelperPackage = mkOption {
      type = types.package;
      description = "The Tubo bg-helper package (from this flake's `packages.bg-helper`).";
    };

    user = mkOption {
      type = types.str;
      default = "tubo";
      description = "User account under which Tubo runs.";
    };

    group = mkOption {
      type = types.str;
      default = "tubo";
      description = "Group under which Tubo runs.";
    };

    dataDir = mkOption {
      type = types.path;
      default = "/var/lib/tubo";
      description = "Directory used for mutable state.";
    };

    address = mkOption {
      type = types.str;
      default = "127.0.0.1";
      description = "Address the backend listens on.";
    };

    port = mkOption {
      type = types.port;
      default = 3000;
      description = "Port the backend listens on.";
    };

    url = mkOption {
      type = types.str;
      default = "http://localhost:${toString cfg.port}";
      description = ''
        Public URL of the backend, as seen by the browser. This is what the
        frontend uses to talk to the API.
      '';
    };

    bgHelper = {
      port = mkOption {
        type = types.port;
        default = 3005;
        description = "Port the bg-helper service listens on.";
      };
    };

    frontend = {
      enable = mkOption {
        type = types.bool;
        default = true;
        description = "Serve the compiled frontend as static files with nginx.";
      };

      address = mkOption {
        type = types.str;
        default = "127.0.0.1";
        description = "Address the frontend listens on.";
      };

      port = mkOption {
        type = types.port;
        default = 8080;
        description = "Port the frontend listens on.";
      };

      openFirewall = mkOption {
        type = types.bool;
        default = false;
        description = "Open the frontend port in the firewall.";
      };
    };

    settings = mkOption {
      type = types.attrsOf types.str;
      default = { };
      description = "Extra environment variables passed to the backend.";
    };

    configFile = mkOption {
      type = types.nullOr types.path;
      default = null;
      description = ''
        Path to a custom `config.edn` overriding the one bundled with the
        backend. When unset the built-in defaults are used. The file is added
        to the Nix store, so do not store secrets in it (use the `database`
        options or `environmentFile` for those).
      '';
    };

    database = {
      createLocally = mkOption {
        type = types.bool;
        default = true;
        description = "Create the database and database user locally.";
      };

      host = mkOption {
        type = types.str;
        default = "127.0.0.1";
        description = "PostgreSQL server host (ignored when createLocally is true).";
      };

      port = mkOption {
        type = types.port;
        default = 5432;
        description = "PostgreSQL server port.";
      };

      name = mkOption {
        type = types.str;
        default = "tubo";
        description = "PostgreSQL database name.";
      };

      user = mkOption {
        type = types.str;
        default = "tubo";
        description = "PostgreSQL user name.";
      };

      passwordFile = mkOption {
        type = types.nullOr types.path;
        default = null;
        description = ''
          Path to a file containing the password for {option}`services.tubo.database.user`.

          When {option}`services.tubo.database.createLocally` is true and this is
          `null`, a random password is generated in
          {file}`''${dataDir}/db-password` on first activation and applied to the
          database role. When connecting to an external database this is required
          so the password can be passed to the backend.
        '';
      };
    };
  };

  config = mkIf cfg.enable (
    let
      backendLauncher = pkgs.writeShellApplication {
        name = "tubo-backend-launcher";
        runtimeInputs = [ pkgs.coreutils ];
        text = ''
          DB_PASSWORD="$(<"''${CREDENTIALS_DIRECTORY}/db-password")"
          export DB_PASSWORD
          exec ${lib.getExe' cfg.backendPackage "tubo-backend"} "$@"
        '';
      };

      baseEnv = {
        TUBO_ENV = "prod";
        BACKEND_PORT = toString cfg.port;
        BACKEND_URL = cfg.url;
        BG_HELPER_URL = "http://127.0.0.1:${toString cfg.bgHelper.port}";
        DB_NAME = cfg.database.name;
        DB_USERNAME = cfg.database.user;
        DB_HOST = dbHost;
        DB_PORT = toString cfg.database.port;
      }
      // lib.optionalAttrs (cfg.configFile != null) { TUBO_CONFIG = cfg.configFile; }
      // cfg.settings;

      environmentFile = pkgs.writeText "tubo-backend.env" (
        lib.concatStringsSep "\n" (lib.mapAttrsToList (k: v: "${k}=${v}") baseEnv)
      );
    in
    {
      assertions = [
        {
          assertion = cfg.database.createLocally -> config.services.postgresql.enable;
          message = "services.tubo.database.createLocally requires PostgreSQL to be enabled";
        }
        {
          assertion = cfg.database.createLocally || cfg.database.passwordFile != null;
          message = "services.tubo requires database.passwordFile when database.createLocally is false";
        }
      ];

      services.postgresql = mkIf cfg.database.createLocally {
        enable = true;
        ensureDatabases = [ cfg.database.name ];
        ensureUsers = [
          {
            name = cfg.database.user;
            ensureDBOwnership = true;
          }
        ];
      };

      users.users.${cfg.user} = {
        isSystemUser = true;
        group = cfg.group;
        home = cfg.dataDir;
      };
      users.groups.${cfg.group} = { };

      networking.firewall = mkIf cfg.frontend.openFirewall {
        allowedTCPPorts = [ cfg.frontend.port ];
      };

      systemd.services.tubo-init-credentials = mkIf needsGeneratedPassword {
        description = "Tubo database password initialization";
        wantedBy = [ "tubo-backend.service" ];
        before = [ "tubo-backend.service" ];
        environment.TUBO_PASSWORD_FILE = toString passwordFile;
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          User = cfg.user;
          Group = cfg.group;
          StateDirectory = "tubo";
          StateDirectoryMode = "0750";
          UMask = "0027";
        };
        script = ''
          if [ ! -s "$TUBO_PASSWORD_FILE" ]; then
            ${pkgs.openssl}/bin/openssl rand -hex 24 > "$TUBO_PASSWORD_FILE"
            chmod 0400 "$TUBO_PASSWORD_FILE"
          fi
        '';
      };

      systemd.services.tubo-initdb = mkIf cfg.database.createLocally {
        description = "Tubo database role initialization";
        wantedBy = [ "tubo-backend.service" ];
        before = [ "tubo-backend.service" ];
        requires = [
          "postgresql.service"
        ]
        ++ optionals needsGeneratedPassword [ "tubo-init-credentials.service" ];
        after = [
          "postgresql.service"
          "postgresql.target"
        ]
        ++ optionals needsGeneratedPassword [ "tubo-init-credentials.service" ];
        path = [ config.services.postgresql.package ];
        environment.PGUSER = "postgres";
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          User = "postgres";
          LoadCredential = "db-password:${toString passwordFile}";
        };
        script = ''
          set -euo pipefail
          password="$(cat "''${CREDENTIALS_DIRECTORY}/db-password")"
          escaped="''${password//\'/\'\'}"
          printf 'ALTER ROLE "%s" WITH LOGIN PASSWORD %s;\n' \
            "${cfg.database.user}" "'"''${escaped}"'" \
            | psql -v ON_ERROR_STOP=1
        '';
      };

      systemd.services.tubo-bg-helper = {
        description = "Tubo bg-helper";
        wantedBy = [ "multi-user.target" ];
        after = [ "network.target" ];
        environment.BG_HELPER_PORT = toString cfg.bgHelper.port;
        serviceConfig = hardened // {
          ExecStart = "${lib.getExe' cfg.bgHelperPackage "bg-helper"}";
          DynamicUser = true;
          Restart = "on-failure";
        };
      };

      systemd.services.tubo-backend = {
        description = "Tubo backend";
        wantedBy = [ "multi-user.target" ];
        after = [
          "network.target"
          "tubo-bg-helper.service"
        ]
        ++ optionals needsGeneratedPassword [ "tubo-init-credentials.service" ]
        ++ optionals cfg.database.createLocally [ "tubo-initdb.service" ];
        requires = [
          "tubo-bg-helper.service"
        ]
        ++ optionals needsGeneratedPassword [ "tubo-init-credentials.service" ]
        ++ optionals cfg.database.createLocally [ "tubo-initdb.service" ];
        environment = baseEnv;
        serviceConfig = hardened // {
          ExecStart = lib.getExe backendLauncher;
          User = cfg.user;
          Group = cfg.group;
          StateDirectory = "tubo";
          StateDirectoryMode = "0750";
          WorkingDirectory = cfg.dataDir;
          EnvironmentFile = [ environmentFile ];
          LoadCredential = "db-password:${toString passwordFile}";
          Restart = "on-failure";
        };
      };

      systemd.services.tubo-frontend = mkIf cfg.frontend.enable {
        description = "Tubo frontend";
        wantedBy = [ "multi-user.target" ];
        after = [ "network.target" ];
        serviceConfig = hardened // {
          ExecStart = "${lib.getExe pkgs.nginx} -e stderr -c ${pkgs.writeText "tubo-frontend-nginx.conf" ''
            daemon off;
            pid /run/tubo-frontend/nginx.pid;
            error_log stderr;
            events { }
            http {
              include ${pkgs.nginx}/conf/mime.types;
              default_type application/octet-stream;
              access_log off;
              error_log stderr;
              server {
                listen ${cfg.frontend.address}:${toString cfg.frontend.port};
                root ${cfg.frontendPackage};
                index index.html;
                location / {
                  try_files $uri /index.html;
                }
              }
            }
          ''}";
          User = cfg.user;
          Group = cfg.group;
          RuntimeDirectory = "tubo-frontend";
          RuntimeDirectoryMode = "0700";
          Restart = "on-failure";
        };
      };
    }
  );

  meta.maintainers = [ ];
}
