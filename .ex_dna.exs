%{
  # File globs, not directories: ExDNA takes `apps/*/lib` for files, reads none of them and
  # passes. `mix ci.sources` fails on a pattern that matches no file.
  paths: ["apps/*/lib/**/*.ex", "codegen/**/*.ex", "dev/**/*.ex"],
  # Written by `mix rustq.gen` and `mix gpui.tailwind.palette`.
  ignore: [
    "apps/gpui/lib/gpui/native/facade.ex",
    "apps/gpui/lib/gpui/native/generated.ex",
    "apps/gpui/lib/gpui/tailwind/palette.ex"
  ],
  # A file not parsed in time is left out without a word; the default is 5 seconds.
  parse_timeout: 60_000,
  # The same four aliases at the top of two modules aren't duplicated code.
  excluded_macros: [:alias]
}
