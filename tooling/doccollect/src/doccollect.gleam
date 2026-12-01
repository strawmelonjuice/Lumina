import child_process
import gleam/dict
import gleam/dynamic/decode
import gleam/erlang/application
import gleam/io
import gleam/json
import gleam/list
import gleam/result
import gleam/string
import simplifile

type Config {
  Config(gleam_packages: dict.Dict(String, #(String, String)))
}

fn config_to_json(config: Config) -> json.Json {
  let Config(gleam_packages:) = config
  json.object([
    #(
      "gleam_packages",
      json.dict(gleam_packages, fn(string) { string }, fn(value) {
        json.preprocessed_array([
          json.string(value.0),
          json.string(value.1),
        ])
      }),
    ),
  ])
}

fn config_decoder() -> decode.Decoder(Config) {
  use gleam_packages <- decode.field(
    "gleam_packages",
    decode.dict(decode.string, {
      use a <- decode.field(0, decode.string)
      use b <- decode.field(1, decode.string)

      decode.success(#(a, b))
    }),
  )
  decode.success(Config(gleam_packages:))
}

pub fn main() -> Nil {
  let assert Ok(build_dir) = simplifile.resolve("../../docs/build")
  let assert Ok(out_dir) = simplifile.resolve("../../docs/target")
  let assert Ok(src_dir) = simplifile.resolve("../../docs/source")
  let _ = simplifile.create_directory_all(build_dir)
  let _ = simplifile.create_directory_all(out_dir)
  let assert Ok(settings_json) = simplifile.resolve(src_dir <> "/settings.json")

  io.println_error("Lumina documentation compiler")
  io.println_error(
    "Building documentation for gleam packages as defined in " <> settings_json,
  )
  use config <- get_config(settings_json)
  dict.each(config.gleam_packages, fn(section, package) {
    let #(path, package_name) = package
    build_gleam_doc(path, package_name, build_dir, section)
  })
  Nil
}

fn build_gleam_doc(
  path: String,
  package_name: String,
  build_dir: String,
  section: String,
) -> Result(Nil, simplifile.FileError) {
  let assert Ok(..) =
    child_process.exec("gleam", with: ["docs", "build"], in: path)
    as { "Expected to be able to generate docs in " <> path }
  let local_build_dir = build_dir <> "/" <> section
  let assert Ok(..) =
    simplifile.copy_directory(
      path <> "/build/dev/docs/" <> package_name,
      to: local_build_dir,
    )
  let section_html_list =
    read_dir_recursive(local_build_dir)
    |> list.filter(string.ends_with(_, "html"))
    |> echo
  Nil
  |> Ok
}

fn read_dir_recursive(dir: String) -> List(String) {
  let assert Ok(dir) = simplifile.resolve(dir)
  let assert Ok(contents) = simplifile.read_directory(dir)
    as { "Could not read " <> dir }
  list.map(contents, fn(z) {
    let assert Ok(dir) = simplifile.resolve(dir <> "/" <> z)
    let assert Ok(dir_is_dir) = simplifile.is_directory(dir)
    case dir_is_dir {
      True -> read_dir_recursive(dir)
      False -> [dir]
    }
  })
  |> list.flatten
}

fn get_config(settings_json: String, cb: fn(Config) -> a) -> a {
  case
    simplifile.read(settings_json)
    |> result.replace_error(Nil)
    |> result.try(fn(z) {
      json.parse(z, config_decoder())
      |> result.replace_error(Nil)
    })
  {
    Ok(config) -> {
      cb(config)
    }
    Error(_) -> {
      io.println_error(
        "Couldn't read settings from "
        <> settings_json
        <> ". Please make sure it follows this format:",
      )
      io.println({
        Config(
          gleam_packages: [
            #("instance", #("../../lumina/backend/", "lumina_server")),
          ]
          |> dict.from_list,
        )
        |> config_to_json
        |> json.to_string
      })
      panic as { "Couldn't read settings from " <> settings_json }
    }
  }
}
