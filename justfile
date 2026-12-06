set shell := ["sh", "-cuo", "pipefail"]
oat_version := "0.6.2"
export LUMINA_CONF_DIR := `mkdir -p "$(pwd)/lumina/backend/build/data/config" && echo "$(pwd)/lumina/backend/build/data/config"`
export LUMINA_DATA_DIR := `mkdir -p "$(pwd)/lumina/backend/build/data/data" && echo "$(pwd)/lumina/backend/build/data/data"`
export LUMINA_DB_URL := "postgresql://postgres@127.0.0.1:5432/postgres?sslmode=disable"

[private]
default:
	@just --list
	@echo "Data is stored in $LUMINA_DATA_DIR, configuration in $LUMINA_CONF_DIR."

[doc('Vendor dependencies and prepare files for building Lumina')]
prepare-build:
	prepare-build

[doc('Migrate or initialise database and update Squirrel with it. This requires the database, so either run it from just
dev or start the database by hand.')]
migrate $DATABASE_URL=`echo "$LUMINA_DB_URL"`:
	dbmate up
	cd ./lumina/backend/ && (gleam run --no-print-progress -m squirrel check || gleam run --no-print-progress -m squirrel)

[doc('Manually start the postgres database.')]
start-db:
	if ! pg_ctl status >/dev/null 2>&1 ; then pg_ctl -D "$PGDATA" -l "$LOG_PATH" -o "-c listen_addresses=\"127.0.0.1\"" start; fi
	@echo "Be sure to run pg_ctl stop when done!"

[doc("Build and test Lumina instance, including database.")]
test-instance: prepare-build
	if ! pg_ctl status >/dev/null 2>&1 ; then pg_ctl -D "$PGDATA" -l "$LOG_PATH" -o "-c listen_addresses=\"127.0.0.1\"" start; fi
	just migrate || echo "Something went wrong running 'just migrate'."
	trap 'pg_ctl stop' EXIT; (cd ./lumina/backend && gleam test)

[doc("Build and test Lumina SPA.")]
test-spa:
	cd ./lumina/web/initialiser/ && gleam test --target javascript --runtime deno

[doc("Build and test both SPA and instance.")]
[parallel]
test: test-spa test-instance

[doc('Build Lumina.')]
build: prepare-build
	cd ./lumina/backend && gleam export erlang-shipment

[doc('Continuously build and run Lumina, including database.')]
dev:
	if ! pg_ctl status >/dev/null 2>&1 ; then pg_ctl -D "$PGDATA" -l "$LOG_PATH" -o "-c listen_addresses=\"127.0.0.1\"" start; fi
	just migrate || echo "Something went wrong running 'just migrate'."
	trap 'pg_ctl stop' EXIT; watchexec --restart --verbose --wrap-process=session --stop-signal SIGTERM --exts gleam,mjs,mts,djot,css --debounce 500ms -- just run

[doc('Runs gleam clean for all Gleam packages within the repository, as well as clear the database.')]
clean:
	cd ./lumina/backend/ && gleam clean
	cd ./lumina/web/initialiser/ && gleam clean

update-elp:
	#!/usr/bin/env bash
	set -euo pipefail
	backend_dir="$(pwd)/lumina/backend"
	app_name=$(awk -F'"' '/^name[[:space:]]*=/ { print $2; exit }' "$backend_dir/gleam.toml")
	build_dir="$backend_dir/build/dev/erlang/$app_name"

	rm -fr .elp
	mkdir -p .elp

	for erl_file in "$build_dir/_gleam_artefacts/*.erl"; do
		[ -e "$erl_file" ] || continue
		base_name=$(basename "$erl_file")
		already_in_src=$(find src -name "$base_name" -print -quit)
	  	if [ -z "$already_in_src" ]; then
			ln -sf "$(pwd)/$erl_file" ".elp/$base_name"
		fi
	done

	list_deps() {
		for dep_dir in build/dev/erlang/*/; do
			dep_name=$(basename "$dep_dir")
			[ "$dep_name" = "$app_name" ] && continue

			if [ -d "${dep_dir}_gleam_artefacts" ]; then

				dep_src_dir=_gleam_artefacts
				elif find "${dep_dir}src" -maxdepth 1 -iname "*.erl" -print -quit 2>/dev/null | grep -q .; then
				dep_src_dir=src
				else
					continue
				fi

			jq -n --arg name "$dep_name" --arg dir "build/dev/erlang/$dep_name" --arg src_dir "$dep_src_dir" '{name: $name, dir: $dir, src_dirs: [$src_dir], include_dirs: ["include"], ebin: "ebin"}'
		done
	}
	jq -n --arg name "$app_name" --arg include_dir "$build_dir/include" --arg ebin_dir "$build_dir/ebin" --slurpfile deps <(list_deps) '{
	apps: [{
		name: $name,
		dir: ".",
		src_dirs: ["src"],
		extra_src_dirs: [".elp"],
		include_dirs: [$include_dir],
		ebin: $ebin_dir
		}],
		deps: $deps
	}' > .elp.build_info
	echo "wrote .elp.build_info for app \"$app_name\""


