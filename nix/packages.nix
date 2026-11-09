{
  pkgs,
  cljNix,
  src,
}:
let
  pkgsClj = pkgs.extend cljNix.overlays.default;

  cljDepsCache = pkgsClj.mk-deps-cache {
    lockfile = src + "/deps-lock.json";
  };

  npmDepsHash = "sha256-NdD/zEw1sRDqlg7eKdcKz9z46yB3SGTmM1AimO1Il7U=";

  cljsEnv = ''
    export HOME="${cljDepsCache}"
    export JAVA_TOOL_OPTIONS="-Duser.home=${cljDepsCache}"
    export CLJ_CONFIG="${cljDepsCache}/.clojure"
    export GITLIBS="${cljDepsCache}/.gitlibs"
    export CLJ_CACHE="$TMP/cp_cache"
    export NODE_ENV=production
  '';

  frontend = pkgs.buildNpmPackage {
    pname = "tubo-frontend";
    version = "0.1.0";
    inherit src;
    inherit npmDepsHash;

    nativeBuildInputs = [
      pkgs.git
      (pkgs.clojure.override { jdk = pkgs.jdk; })
    ];

    buildPhase = ''
      ${cljsEnv}
      clojure -M:cljs release frontend
    '';

    installPhase = ''
      mkdir -p $out
      cp -r resources/public/. $out/
    '';

    dontNpmBuild = true;
  };

  bg-helper = pkgs.buildNpmPackage {
    pname = "tubo-bg-helper";
    version = "0.1.0";
    inherit src;
    inherit npmDepsHash;

    nativeBuildInputs = [
      pkgs.git
      pkgs.makeWrapper
      (pkgs.clojure.override { jdk = pkgs.jdk; })
    ];

    buildPhase = ''
      ${cljsEnv}
      clojure -M:cljs release bg-helper
    '';

    installPhase = ''
      mkdir -p $out/lib/node_modules $out/bin
      cp -r node_modules/. $out/lib/node_modules/
      cp resources/public/js/bg-helper.js $out/lib/bg-helper.js
      makeWrapper ${pkgs.nodejs}/bin/node $out/bin/bg-helper \
        --add-flags "$out/lib/bg-helper.js" \
        --set NODE_PATH "$out/lib/node_modules"
    '';

    dontNpmBuild = true;
  };

  backend = cljNix.lib.mkCljApp {
    inherit pkgs;
    modules = [
      {
        projectSrc = src;
        name = "tubo-backend";
        version = "0.1.0";
        main-ns = "tubo.core";
        java-opts = [
          "-Dclojure.tools.logging.factory=clojure.tools.logging.impl/jul-factory"
        ];
      }
    ];
  };
in
{
  inherit backend frontend bg-helper;
}
