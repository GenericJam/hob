[
  import_deps: [:stream_data],
  # One plain glob per directory: `mix format` skips what no line names, without a word, and
  # `mix ci.sources` fails on a line that matches no file.
  inputs: [
    "*.exs",
    ".*.exs",
    "codegen/**/*.{ex,exs}",
    "config/**/*.{ex,exs}",
    "dev/**/*.{ex,exs}",
    "support/**/*.{ex,exs}",
    "test/**/*.{ex,exs}",
    "apps/*/mix.exs",
    "apps/*/{lib,test}/**/*.{ex,exs}",
    "apps/gpui/examples/**/*.{ex,exs}"
  ]
]
