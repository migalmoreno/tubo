{
  config,
  pkgs,
  inputs,
}:
{
  process-compose."default" =
    { config, ... }:
    {
      imports = [
        inputs.services-flake.processComposeModules.default
      ];
      services.postgres.tubo-db = {
        enable = true;
        socketDir = "/tmp";
        superuser = "tubo";
        initialDatabases = [
          {
            name = "tubo";
          }
        ];
      };
      cli.preHook = ''
        if [ ! -f resources/public/js/bg-helper.js ]; then
          ${pkgs.clojure}/bin/clojure -M:cljs compile bg-helper
        fi
      '';
      cli.environment.PC_DISABLE_TUI = true;
      cli.options.no-server = true;
      settings.processes = {
        pgweb = {
          environment.PGWEB_DATABASE_URL = config.services.postgres.tubo-db.connectionURI {
            dbName = "tubo";
          };
          command = pkgs.pgweb;
          depends_on.tubo-db.condition = "process_healthy";
        };
        bg-helper = {
          command = "${pkgs.nodejs}/bin/node resources/public/js/bg-helper.js";
        };
      };
    };

  devShells.default = pkgs.mkShell {
    inputsFrom = [
      config.process-compose."default".services.outputs.devShell
    ];
    buildInputs = with pkgs; [
      zprint
      clj-kondo
      clojure
      jdk
      nodejs
      pgformatter
    ];
    shellHook = ''
      export PGHOST=/tmp
      export PGDATABASE=tubo
      export PGUSER=tubo
      npm install
    '';
  };
}
