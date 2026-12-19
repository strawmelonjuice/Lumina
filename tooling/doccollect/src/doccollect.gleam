import child_process
import frontmatter
import gleam/dict
import gleam/dynamic/decode
import gleam/io
import gleam/json
import gleam/list
import gleam/option
import gleam/pair
import gleam/result
import gleam/string
import jot
import lustre/attribute
import lustre/element
import lustre/element/html
import presentable_soup as soup
import simplifile

type Config {
  Config(gleam_packages: dict.Dict(String, #(String, String)))
}

type GleamModule {
  GleamModule(
    /// Of which component (instance, web client, etc. this module is part.)
    component: String,
    href: String,
    label: String,
    doc_html_path: String,
  )
}

type DocPage {
  DocPage(
    section: String,
    path: String,
    title: String,
    content: String,
    source: String,
  )
}

pub fn main() -> Nil {
  let repo_root = find_repository_root()
  let assert Ok(build_dir) = simplifile.resolve(repo_root <> "/docs/build")
  let assert Ok(target_dir) = simplifile.resolve(repo_root <> "/docs/target")
  let out_dir = target_dir <> "/documentation"
  let assert Ok(src_dir) = simplifile.resolve(repo_root <> "/docs/source")
  let _ = simplifile.delete(target_dir)
  let _ = simplifile.create_directory_all(build_dir)
  let _ = simplifile.create_directory_all(out_dir)
  let assert Ok(settings_json) = simplifile.resolve(src_dir <> "/settings.json")

  io.println_error("Lumina documentation compiler")
  io.println_error(
    "Building documentation for gleam packages as defined in " <> settings_json,
  )
  use config <- get_config(settings_json:, repo_root:)
  let sections =
    dict.keys(config.gleam_packages)
    |> list.map(string.replace(_, " ", "_"))
  dict.each(config.gleam_packages, fn(component, package) {
    let component = string.replace(component, " ", "_")
    let #(path, package_name) = package
    gleam_docs_build(path, package_name, build_dir, component)
  })
  let assert Ok(oat) = simplifile.read(repo_root <> "/vendor/oat/oat.min.css")
    as "Missing vendored oat.min.css!"
  let assert Ok(gleam_css) =
    simplifile.read(build_dir <> "/instance/css/index.css")
  let assert Ok(base) =
    simplifile.read(repo_root <> "/lumina/backend/priv/static/lumina-base.css")
  let assert Ok(layout) = simplifile.read(src_dir <> "/docs-layout.css")
  let css =
    oat
    <> "\n"
    <> string.replace(gleam_css, ".theme-dark", ".disabled-theme-dark")
    <> "\n"
    <> base
    <> "\n"
    <> layout
  let assert Ok(Nil) = simplifile.write(out_dir <> "/docs.css", css)
  let assert Ok(Nil) =
    simplifile.copy_file(
      repo_root <> "/vendor/oat/oat.min.js",
      out_dir <> "/oat.min.js",
    )
  let modules =
    list.flat_map(sections, fn(section) {
      let doc_html_path = build_dir <> "/" <> section <> "/index.html"
      let assert Ok(index) = simplifile.read(doc_html_path)

      let scraper =
        soup.elements([soup.with_tag("a"), soup.with_class("module-link")])
        |> soup.return(soup.merge2(
          soup.attributes(),
          soup.text_content(),
          pair.new,
        ))

      let assert Ok(links) = soup.scrape(scraper, index)
      list.map(links, fn(link) {
        let #(attrs, text) = link
        let assert Ok(href) = list.key_find(attrs, "href")
        let href = string.replace(href, "./", "")
        let module_html_path = build_dir <> "/" <> section <> "/" <> href
        let assert Ok(module_source) = simplifile.read(module_html_path)
        let label = module_label(module_source, section, string.concat(text))
        GleamModule(
          component: section,
          href:,
          label:,
          doc_html_path: module_html_path,
        )
      })
    })
  let pages: List(DocPage) =
    ["development", "user"]
    |> list.flat_map(fn(section) {
      let assert Ok(folder) = simplifile.resolve(src_dir <> "/" <> section)
      let assert Ok(folder_files) = simplifile.get_files(folder)
      folder_files
      |> list.filter(fn(filename) {
        string.ends_with(filename, ".dj") || string.ends_with(filename, ".md")
      })
      |> list.filter(fn(filename) {
        !list.any(dict.keys(config.gleam_packages), fn(c) {
          let component = string.replace(c, " ", "_")

          string.ends_with(filename, component <> ".dj")
        })
      })
      |> list.map(dj_to_dp(_, folder, section, repo_root))
    })
  dict.each(config.gleam_packages, fn(component, package) {
    let component = string.replace(component, " ", "_")
    let from = build_dir <> "/" <> component
    let target = out_dir <> "/development/" <> component
    let assert Ok(Nil) = simplifile.copy_directory(from, target)
    let assert Ok(all_target_files) = simplifile.get_files(target)
    let html_target_files =
      list.filter(all_target_files, string.ends_with(_, ".html"))
    list.each(html_target_files, fn(path) {
      let assert Ok(source) = simplifile.read(path)
      let href = string.drop_start(path, string.length(target) + 1)
      let #(source, label, source_file) = case
        list.find(modules, fn(module) {
          module.component == component && module.href == href
        })
      {
        Ok(module) -> #(
          source,
          module.label,
          "Sourced from gleam-built html: "
            <> module.doc_html_path
          |> string.replace(target, from)
          |> string.replace(repo_root <> "/", ""),
        )
        Error(_) ->
          case href {
            "index.html" -> {
              let component_page_djot =
                path
                |> string.replace(out_dir, src_dir)
                |> string.replace(
                  component <> "/index.html",
                  "/component/" <> component <> ".dj",
                )
              #(
                {
                  let assert Ok(src) = simplifile.read(component_page_djot)
                    as {
                      "Couldn't read component page file at "
                      <> component_page_djot
                    }
                  "<main class=\"content\">" <> src |> jot.to_html <> "</main>"
                },
                component
                  |> string.capitalise
                  |> string.replace("_", " "),
                "Djot parsed from: "
                  <> component_page_djot |> string.replace(repo_root <> "/", ""),
              )
            }

            _ -> #(
              source,
              component <> " / " <> string.drop_end(href, 5),
              "Source html: "
                <> path
              |> string.replace(target, from)
              |> string.replace(repo_root <> "/", ""),
            )
          }
      }
      let assert Ok(rendered) =
        reference(
          source:,
          source_file:,
          title: label <> " · Lumina documentation",
          sections:,
          modules:,
          docs: pages,
        )
        as { "Could not render " <> source_file }
      let assert Ok(Nil) = simplifile.write(path, rendered)
    })
  })
  let index =
    page(
      title: "Lumina documentation",
      sections:,
      modules:,
      docs: pages,
      main: html.main([], [
        html.h1([], [html.text("Lumina documentation")]),
        html.p([], [
          html.text("Find user guides and developer references in the sidebar."),
        ]),
        html.blockquote([], [
          html.p([], [
            html.text(
              "This documentation is part of a new documentational process and may heavily be subject to change. Visiting the project's ",
            ),
            html.a(
              [
                attribute.href(
                  "https://radicle.network/nodes/rosa.radicle.network/rad%3Az3KozhW4C7ykQoe65DX8yUUGEHcdA",
                ),
              ],
              [html.text("repository")],
            ),
            html.text(" may help in case of uncertainties."),
          ]),
        ]),
      ])
        |> element.to_string,
      active: "",
      source_file: "",
    )
  let assert Ok(Nil) = simplifile.write(out_dir <> "/index.html", index)
  list.each(pages, page_writer(_, out_dir, sections, modules, pages))
  let assert Ok(Nil) =
    simplifile.write(
      target_dir <> "/index.html",
      "<!doctype html><html><head><meta http-equiv=\"refresh\" content=\"0; url=documentation/\"><title>Lumina documentation</title></head><body><a href=\"documentation/\">Lumina documentation</a></body></html>",
    )
  io.println("Documentation written to " <> out_dir)
}

fn dj_to_dp(
  filename: String,
  folder: String,
  section: String,
  repo_root: String,
) -> DocPage {
  case string.ends_with(filename, ".md") {
    True ->
      io.println_error(
        "Markdown file '" <> filename <> "' will be interpreted as Djot!",
      )
    False -> Nil
  }
  let relative = string.drop_start(filename, string.length(folder) + 1)
  let path = section <> "/" <> string.drop_end(relative, 3) <> ".html"
  let assert Ok(source) = simplifile.read(filename)
  let parsed = frontmatter.extract(source)
  let assert option.Some(metadata) = parsed.frontmatter
    as { "Djot page " <> filename <> " misses JSON frontmatter" }
  let assert Ok(title) =
    json.parse(metadata, {
      use title <- decode.field("title", decode.string)
      decode.success(title)
    })
  DocPage(
    section:,
    path:,
    title:,
    content: jot.to_html(parsed.content),
    source: "Djot parsed from: "
      <> filename |> string.replace(repo_root <> "/", ""),
  )
}

fn page_writer(
  doc: DocPage,
  out_dir: String,
  sections: List(String),
  modules: List(GleamModule),
  docs: List(DocPage),
) -> Result(Nil, simplifile.FileError) {
  // let depth = string.split(doc.path, "/") |> list.length
  // let root = list.repeat("../", depth - 1) |> string.concat
  let output = out_dir <> "/" <> doc.path
  let parent =
    output
    |> string.split("/")
    |> list.reverse
    |> list.drop(1)
    |> list.reverse
    |> string.join("/")
  let assert Ok(Nil) = simplifile.create_directory_all(parent)
  let page =
    page(
      title: doc.title <> " · Lumina documentation",
      sections:,
      modules:,
      docs:,
      main: "<main>" <> doc.content <> "</main>",
      active: doc.section,
      source_file: doc.source,
    )
  let assert Ok(Nil) = simplifile.write(output, page)
}

fn gleam_docs_build(
  path: String,
  package_name: String,
  build_dir: String,
  section: String,
) -> Result(Nil, simplifile.FileError) {
  let assert Ok(output) =
    child_process.exec("gleam", with: ["docs", "build"], in: path)
  // io.println(output.output)
  let assert 0 = output.status_code as { "Gleam docs build failed in " <> path }
  let assert Ok(Nil) =
    simplifile.copy_directory(
      path <> "/build/dev/docs/" <> package_name,
      to: build_dir <> "/" <> section,
    )
}

fn find_repository_root() {
  case
    child_process.shell("git rev-parse --show-toplevel")
    |> result.map(string.trim)
  {
    Ok(root) -> root
    Error(..) -> {
      case
        child_process.shell("git rev-parse --show-toplevel")
        |> result.map(string.trim)
      {
        Ok(root) -> root
        Error(_) -> {
          let assert Ok(guess) = simplifile.resolve("../..")
          io.println_error(
            "Neither jj nor git succeeded to return the repository root, assuming "
            <> guess,
          )
          guess
        }
      }
    }
  }
}

fn get_config(
  cb: fn(Config) -> a,
  settings_json settings_json: String,
  repo_root repo_root: String,
) -> a {
  case
    simplifile.read(settings_json)
    |> result.replace_error(Nil)
    |> result.try(fn(z) {
      json.parse(z, {
        use gleam_packages <- decode.field(
          "gleam_packages",
          decode.dict(decode.string, {
            use package_path <- decode.field(0, decode.string)
            use package_name <- decode.field(1, decode.string)
            let package_path = {
              let assert Ok(resolved) =
                simplifile.resolve(repo_root <> package_path)
              case simplifile.is_directory(resolved) {
                Ok(True) -> resolved
                _ -> panic as { package_path <> ": Package does not exist." }
              }
            }
            decode.success(#(package_path, package_name))
          }),
        )
        decode.success(Config(gleam_packages:))
      })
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
        let Config(gleam_packages:) =
          Config(
            gleam_packages: [
              #(
                "instance",
                #(
                  {
                    let assert Ok(server_package) =
                      simplifile.resolve(repo_root <> "/lumina/backend/")
                    server_package
                  },
                  "lumina_server",
                ),
              ),
            ]
            |> dict.from_list,
          )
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
        |> json.to_string
      })
      panic as { "Couldn't read settings from " <> settings_json }
    }
  }
}

fn module_label(source: String, section: String, fallback: String) -> String {
  let main = case
    extract(
      source:,
      opening: "<main class=\"content\">",
      closing: "</main>",
      tag: "main",
      class: "content",
    )
  {
    Ok(main) -> main
    Error(_) -> ""
  }
  // Gleam emits the generated module-name h1 first. Authored breadcrumb and
  // title, if present, must be the first two blocks immediately following it.
  case string.split_once(main, "</h1>") {
    Ok(#(_, rest)) -> {
      let rest = string.trim(rest)
      case string.split_once(rest, "</p>") {
        Ok(#(paragraph, after)) -> {
          let paragraph = paragraph <> "</p>"
          let title = string.trim(after)
          case
            string.starts_with(paragraph, "<p><strong>")
            && string.starts_with(title, "<h1>")
          {
            True -> {
              let breadcrumb =
                soup.element([soup.with_tag("strong")])
                |> soup.return(soup.text_content())
                |> soup.scrape(paragraph)
              let heading =
                soup.element([soup.with_tag("h1")])
                |> soup.return(soup.text_content())
                |> soup.scrape(title)
              case breadcrumb, heading {
                Ok(b), Ok(h) ->
                  string.trim(string.concat(b))
                  <> " "
                  <> string.trim(string.concat(h))
                _, _ -> section <> " / " <> fallback
              }
            }
            False -> section <> " / " <> fallback
          }
        }
        _ -> section <> " / " <> fallback
      }
    }
    _ -> section <> " / " <> fallback
  }
}

fn reference(
  source source: String,
  source_file source_file: String,
  title title: String,
  sections sections: List(String),
  modules modules: List(GleamModule),
  docs docs: List(DocPage),
) -> Result(String, Nil) {
  case
    extract(
      source:,
      opening: "<main class=\"content\">",
      closing: "</main>",
      tag: "main",
      class: "content",
    )
  {
    Error(_) -> Error(Nil)
    Ok(main) ->
      Ok(page(
        title:,
        sections:,
        modules:,
        docs:,
        main:,
        active: "development",
        source_file:,
      ))
  }
}

fn doc_links(
  docs docs: List(DocPage),
  section section: String,
) -> element.Element(a) {
  html.ul(
    [],
    docs
      |> list.filter(fn(doc) { doc.section == section })
      |> list.map(fn(doc) {
        html.li([], [
          html.a([attribute.href("/documentation/" <> doc.path)], [
            element.text(doc.title),
          ]),
        ])
      }),
  )
}

fn page(
  title title: String,
  sections sections: List(String),
  modules modules: List(GleamModule),
  docs docs: List(DocPage),
  main main: String,
  active active: String,
  source_file source_file: String,
) -> String {
  let page =
    html.html([attribute.lang("en")], [
      html.head([], [
        html.meta([attribute.charset("utf-8")]),
        html.meta([
          attribute.name("viewport"),
          attribute.content("width=device-width, initial-scale=1"),
        ]),
        html.title([], title),
        html.link([
          attribute.rel("stylesheet"),
          attribute.href("/documentation/docs.css"),
        ]),
        html.script(
          [
            attribute.attribute("defer", ""),
            attribute.src("/documentation/oat.min.js"),
          ],
          "",
        ),
      ]),
      html.body([attribute.data("sidebar-layout", "")], [
        html.header([attribute.data("topnav", "")], [
          html.button(
            [
              attribute.class("outline p-3"),
              attribute.styles([
                #("padding", "var(--space-1)"),
                #("margin-inline", "var(--space-2)"),
              ]),
              attribute.aria_label("Toggle menu"),
              attribute.data("sidebar-toggle", ""),
            ],
            [html.text("☰")],
          ),
          html.a([attribute.href("/documentation")], [
            element.text("Lumina · Documentation"),
          ]),
        ]),
        html.aside([attribute.data("sidebar", "")], [
          html.header([], [element.text("Documentation")]),
          html.nav([attribute.attribute("aria-label", "Documentation")], [
            html.details(
              case active == "user" {
                True -> [attribute.attribute("open", "")]
                False -> []
              },
              [
                html.summary([], [element.text("Using Lumina")]),
                doc_links(docs:, section: "user"),
              ],
            ),
            html.details(
              case active == "development" {
                True -> [attribute.attribute("open", "")]
                False -> []
              },
              [
                html.summary([], [element.text("Developing Lumina")]),
                html.ul(
                  [],
                  list.map(sections, fn(section) {
                    html.li([], [
                      html.a(
                        [
                          attribute.href(
                            "/documentation/development/"
                            <> section
                            <> "/index.html",
                          ),
                        ],
                        [
                          element.text(
                            section
                            |> string.capitalise
                            |> string.replace("_", " "),
                          ),
                        ],
                      ),
                    ])
                  }),
                ),
                doc_links(docs:, section: "development"),
                html.p([], [element.text("Code")]),
                html.ul(
                  [],
                  list.map(modules, fn(module) {
                    html.li([], [
                      html.a(
                        [
                          attribute.href(
                            "/documentation/development/"
                            <> module.component
                            <> "/"
                            <> module.href,
                          ),
                        ],
                        [element.text(module.label)],
                      ),
                    ])
                  }),
                ),
              ],
            ),
          ]),
        ]),
        element.unsafe_raw_html(
          "",
          "main",
          [attribute.data("reference-content", "")],
          main
          |> string.remove_prefix("<main>")
          |> string.remove_prefix("<main class=\"content\">")
          |> string.remove_suffix("</main>")
            <> html.p(
            [
              attribute.styles([
                #("color", "var(--muted)"),
                #("font-size", "0.9em"),
              ]),
            ],
            [element.text(source_file)],
          )
          |> element.to_string(),
        ),
      ]),
    ])
  "<!doctype html>\n" <> element.to_string(page)
}

fn extract(
  source source: String,
  opening opening: String,
  closing closing: String,
  tag tag: String,
  class class: String,
) -> Result(String, Nil) {
  let query =
    soup.element([soup.with_tag(tag), soup.with_class(class)])
    |> soup.return(soup.element_tree())
  use _ <- result.try(soup.scrape(query, source) |> result.replace_error(Nil))
  // Fail closed on changed templates, duplicates or ambiguous closing markers.
  case string.split(source, opening) {
    [before, after_open] ->
      case string.split(after_open, closing) {
        [inside, _] -> {
          // A nested same-tag element or a closing marker before the opening
          // invalidates this simple delimiter strategy. This can reject harmless
          // text/comments, deliberately preferring rejection to corrupted output.
          case
            string.contains(before, closing)
            || string.contains(inside, "<" <> tag)
          {
            True -> Error(Nil)
            False -> Ok(opening <> inside <> closing)
          }
        }
        _ -> Error(Nil)
      }
    _ -> Error(Nil)
  }
}
