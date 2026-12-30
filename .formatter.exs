[
  import_deps: [:stream_data],
  # One plain glob per directory: `mix format` skips what no line names, without a word, and
  # `mix ci.sources` fails on a line that matches no file.
  inputs: [
    # Named, not `*.exs`: `mix rustler_precompiled.download` writes a checksum file here.
    "mix.exs",
    "rustq.exs",
    ".*.exs",
    "codegen/**/*.{ex,exs}",
    "config/**/*.{ex,exs}",
    "dev/**/*.{ex,exs}",
    "support/**/*.{ex,exs}",
    "test/**/*.{ex,exs}",
    "apps/*/mix.exs",
    "apps/*/lib/**/*.{ex,exs}",
    "apps/*/test/**/*.{ex,exs}",
    "apps/gpui/examples/**/*.{ex,exs}"
  ]
]
