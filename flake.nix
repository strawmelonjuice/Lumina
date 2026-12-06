{
  description = "Lumina flake";
  inputs = {
    nixpkgs.url = "https://channels.nixos.org/nixos-unstable/nixexprs.tar.zst";
    flake-compat.url = "github:edolstra/flake-compat";
  };
  outputs =
    {
      self,
      nixpkgs,
      flake-compat,
    }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs { inherit system; };

      oatVersion = "0.6.2";

      oatJs = pkgs.fetchurl {
        url = "https://unpkg.com/@knadh/oat@${oatVersion}/oat.min.js";
        hash = "sha256-Gy/KLTDGBKRpTK4huaxWVRomC7Jyg4XH/ernagO0nvw=";
      };

      oatCss = pkgs.fetchurl {
        url = "https://unpkg.com/@knadh/oat@${oatVersion}/oat.min.css";
        hash = "sha256-9jvC3Vd3Fh2xiGdsA+4xk85yMOTnsHdLcY7MZo3h2LE=";
      };

      oatVendorDir = pkgs.runCommand "oat-vendor" { } ''
        mkdir -p $out
        cp ${oatJs} $out/oat.min.js
        cp ${oatCss} $out/oat.min.css
        echo "${oatVersion}" > $out/.rev
      '';

      gleamLockSrc = pkgs.lib.fileset.toSource {
        root = ./.;
        fileset = pkgs.lib.fileset.fileFilter (
          file: file.name == "gleam.toml" || file.name == "manifest.toml"
        ) ./.;
      };
      subPackages = [
        "backend"
        "web/initialiser"
        "messages"
      ];
      dependencies = {
        gleam = pkgs.gleam
        # gleam-local
        ;
        node = pkgs.nodejs_27;
        curl = pkgs.curl;
        erlang = pkgs.beam29Packages.erlang;
        rebar3 = pkgs.beam29Packages.rebar3;
        elp = pkgs.erlang-language-platform;
        clang = pkgs.clang;
        esbuild = pkgs.esbuild;
        watchexec = pkgs.watchexec;
        postgres = pkgs.postgresql_18;
        dbmate = pkgs.dbmate;

        just = pkgs.just;

        libs = pkgs.stdenv.mkDerivation {
          pname = "lumina-gleam-deps";
          version = "1.0";
          src = gleamLockSrc;

          dontFixup = true;
          nativeBuildInputs = [
            deps.gleam
            deps.erlang
            deps.rebar3
            pkgs.cacert
            pkgs.git
            pkgs.nukeReferences
          ];

          buildPhase = ''
            export HOME=$(mktemp -d)

            ${pkgs.lib.concatMapStringsSep "\n" (pkg: ''
              (cd "./lumina/${pkg}" && gleam deps download)
            '') subPackages}
          '';

          installPhase = ''
            ${pkgs.lib.concatMapStringsSep "\n" (pkg: ''
              mkdir -p "$out/${pkg}"
              cp -r "./lumina/${pkg}/build/packages" "$out/${pkg}/packages"
            '') subPackages}
              find "$out" -type f -exec nuke-refs {} +
          '';

          outputHashMode = "recursive";
          outputHashAlgo = "sha256";
          outputHash = "sha256-mmsuzZShGU6y/b6aWVAkMWRTWiLpGmtUXjN6cfAGOGw=";
        };
      };
      deps = dependencies;

      scripts = {
        prepare-build = pkgs.writeShellScriptBin "prepare-build" ''
          set -euo pipefail

          # Write prelude to SPA src directory
          [ ! -f ./lumina/web/initialiser/prelude.mts ] && gleam export typescript-prelude > ./lumina/web/initialiser/prelude.mts || echo ""

          # Build SPA
          (cd ./lumina/web/initialiser && gleam build)

          # Create bundleable export from Oat's JS.
          echo 'export function oat () {' > ./lumina/web/initialiser/build/dev/javascript/lumina_spa/oat.mjs
          cat ${oatJs} >> ./lumina/web/initialiser/build/dev/javascript/lumina_spa/oat.mjs
          echo '}' >> ./lumina/web/initialiser/build/dev/javascript/lumina_spa/oat.mjs

          # Patch SPA, Oat and Lustre Server Component runtime into Lumina a single web js bundle.
          echo 'import { main } from "./lumina_spa.mjs"; import { ServerComponent } from "../lustre/priv/static/lustre-server-component.mjs"; import { oat } from "./oat.mjs"; document.addEventListener("DOMContentLoaded", main()); oat()' > "./lumina/web/initialiser/build/dev/javascript/lumina_spa/client.mjs"
          ${deps.esbuild}/bin/esbuild ./lumina/web/initialiser/build/dev/javascript/lumina_spa/client.mjs \
            --bundle --format=esm --platform=browser \
            --outfile=./lumina/backend/priv/client.js
          ${deps.esbuild}/bin/esbuild ./lumina/web/initialiser/build/dev/javascript/lumina_spa/client.mjs \
            --bundle --format=esm --platform=browser --minify \
            --outfile=./lumina/backend/priv/client.min.js

          # Bundle Oat into Lumina web css bundle.
          echo -en "/*\n* Lumina/Peonies\n* Copyright (C) 2018-2026 MLC 'Strawmelonjuice' Bloeiman and contributors.\n*\n* This software is licensed under the European Union Public Licence (EUPL) v1.2.\n* You may not use this work except in compliance with the Licence.\n* You may obtain a copy of the Licence at: https://joinup.ec.europa.eu/collection/eupl/eupl-text-eupl-12\n*\n* AI TRAINING NOTICE: Rights for TDM and AI training are EXPRESSLY RESERVED\n* under Art 4(3) Dir 2019/790. AI training constitutes a Derivative Work. \n* See LICENCE file in the repository root for full details.\n*\n*\n* This software is provided "AS IS", WITHOUT WARRANTY OF ANY KIND.\n* See the Licence for the specific language governing permissions and limitations.\n*\n* This bundled file also contains CSS contents for Oat CSS, which is licenced under MIT <https://github.com/knadh/oat/blob/master/LICENSE>. Big thank you to Kailash Nadh for this library.\n*/" > "./lumina/backend/priv/lumina.css"
          echo -en "\n\n/* Oat.css {{ oat_version }} */\n" >> "./lumina/backend/priv/lumina.css"
          cat ${oatCss} >> "./lumina/backend/priv/lumina.css"
          # And Lumina's own.
          echo -en "\n\n/* Lumina's own styles */\n" >> "./lumina/backend/priv/lumina.css"
          cat ./lumina/backend/priv/static/lumina-base.css >> "./lumina/backend/priv/lumina.css"
          cat ./lumina/backend/priv/static/lumina-extended.css >> "./lumina/backend/priv/lumina.css"

          # Minify the css bundle
          ${deps.esbuild}/bin/esbuild lumina/backend/priv/lumina.css \
            --loader:.css=css --minify \
            --outfile=lumina/backend/priv/lumina.min.css

          # Also copy over other files, such as licence file.
          cp ./LICENCE ./lumina/backend/priv/licence
          ${scripts.embed-docs}/bin/embed-docs
        '';

        run = pkgs.writeShellScriptBin "run" ''
          set -euo pipefail
          ${scripts.prepare-build}/bin/prepare-build
          (cd ./lumina/backend/ && gleam run)'';
        into-shipment = pkgs.writeShellScriptBin "into-shipment" ''
          set -euo pipefail
        '';
        build-docs = pkgs.writeShellScriptBin "build-docs" "set -euo pipefail\n(cd ./tooling/doccollect/ && gleam run)";
        wisp-deploy-docs = pkgs.writeShellScriptBin "wisp-deploy-docs" ''
          set -euo pipefail
          rm -fr ./docs/target/documentation-wisp && \
          ${scripts.build-docs}/bin/build-docs && \
          cp -r ./docs/target/documentation ./docs/target/documentation-wisp && \
          find "./docs/target/documentation-wisp/" -name "*.html" -type f -exec sed -i 's,"/documentation,"https://sites.wisp.place/did:plc:jgtfsmv25thfs4zmydtbccnn/lumina-documentation,g' {} \;
          ${deps.node}/bin/npx wispctl deploy did:plc:jgtfsmv25thfs4zmydtbccnn --path ./docs/target/documentation-wisp/ --site lumina-documentation && \
          rm -fr ./docs/target/documentation-wisp'';
        embed-docs = pkgs.writeShellScriptBin "embed-docs" ''
          set -euo pipefail
          @[ ! -d "./docs/target/documentation" ] && ${scripts.build-docs}/bin/build-docs || echo "Documentation was generated before, run the build-docs script to regenerate."
          rm -fr ./lumina/backend/priv/static/documentation
          cp -r ./docs/target/documentation ./lumina/backend/priv/static/documentation
        '';
      };

      gleam-local = pkgs.rustPlatform.buildRustPackage rec {
        pname = "gleam";
        version = "1.19.2";
        src = pkgs.fetchFromGitHub {
          owner = "gleam-lang";
          repo = "gleam";
          rev = # Tagged
            "v1.19.2";
          hash = "sha256-L7M1/nGDiB4D+yX1cjQ7mqNQ7YuC1BctLXEvnNjPz7A=";
        };
        cargoLock = {
          lockFile = "${src}/Cargo.lock";
        };
        nativeBuildInputs = [
          pkgs.pkg-config
        ];
        buildInputs = [ pkgs.dbus ];
        doCheck = false;
        dontCargoInstallPostBuildHook = true;
        installPhase = ''
          mkdir -p $out/bin
          find . -name gleam -type f -executable -exec cp {} $out/bin/gleam \;
        '';
      };
      prefixedScripts = pkgs.runCommand "prefixed-scripts" { } ''
        mkdir -p $out/bin
        ${pkgs.lib.concatStringsSep "\n" (
          pkgs.lib.mapAttrsToList (name: pkg: ''
            ln -s "${pkg}/bin/${name}" "$out/bin/lumina-dev:${name}"
          '') scripts
        )}
      '';
      buildInputs = (
        with dependencies;
        [
          gleam
          curl
          erlang
          rebar3
          elp
          clang
          watchexec
          postgres
          dbmate
          node
          just

          prefixedScripts
        ]
      );
    in
    {
      devShells.${system}.default = pkgs.mkShell {
        inherit buildInputs;

        shellHook = ''
          install -Dm644 ${oatVendorDir}/oat.min.css ./vendor/oat/oat.min.css
          install -Dm644 ${oatVendorDir}/oat.min.js ./vendor/oat/oat.min.js
          install -Dm644 ${oatVendorDir}/.rev ./vendor/oat/.rev

          export LUMINA_DEBUG='1'
          export PGDATA="$(pwd)/lumina/backend/build/data/data/.postgres"
          export PGHOST="/tmp"
          export LOG_PATH="$PGDATA/server.log"

          if [ ! -s "$PGDATA/PG_VERSION" ]; then
            mkdir -p "$(dirname "$PGDATA")"
            if initdb -D "$PGDATA" --auth=trust -U postgres; then
              cat >> "$PGDATA/postgresql.conf" <<EOF
          listen_addresses = '127.0.0.1'
          port = 5432
          unix_socket_directories = '$PGHOST'
          EOF
            else
              echo "Could not initialise Lumina's dev database at $PGDATA." >&2
            fi
          fi
          echo "Use just to run these recipes."
        '';
      };
      packages.x86_64-linux.lumina-server = pkgs.stdenv.mkDerivation {
        pname = "lumina-server";
        inherit buildInputs;
        nativeBuildInputs = [ pkgs.makeWrapper ];
        buildPhase = ''
          runHook preBuild

          export HOME=$(mktemp -d)

          # Restore pre-fetched Gleam dependencies
          mkdir -p ./lumina/web/initialiser/build ./lumina/backend/build
          ${pkgs.lib.concatMapStringsSep "\n" (pkg: ''
            mkdir -p "./lumina/${pkg}/build"
            cp -r "${dependencies.libs}/${pkg}/packages" "./lumina/${pkg}/build/packages"
            chmod -R +w "./lumina/${pkg}/build/packages"
          '') subPackages}

          ${scripts.prepare-build}/bin/prepare-build

          (cd ./lumina/backend/ && gleam export erlang-shipment)

          runHook postBuild
        '';
        version = "1.0";
        src = ./.;
        installPhase = ''
          runHook preInstall

          mkdir -p $out/bin
          cp -r  ./lumina/backend/build/erlang-shipment $out/shipment
          chmod +x $out/shipment/entrypoint.sh

          wrapProgram $out/shipment/entrypoint.sh \
            --prefix PATH : ${pkgs.lib.makeBinPath [ dependencies.erlang ]} \
            --add-flags "run"

          ln -s $out/shipment/entrypoint.sh $out/bin/lumina-server

          runHook postInstall
        '';
      };
      packages.x86_64-linux.default = self.packages.x86_64-linux.lumina-server;
    };
}
