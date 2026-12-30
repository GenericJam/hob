%{
  # File globs, not directories: ExDNA takes `apps/*/lib` for files, reads none of them and
  # passes. `mix ci.sources` fails on a pattern that matches no file.
  paths: ["apps/*/lib/**/*.ex", "codegen/**/*.ex", "dev/**/*.ex"],
  # Written by `mix rustq.gen` and `mix hob.tailwind.palette`.
  ignore: [
    "apps/hob/lib/hob/native/facade.ex",
    "apps/hob/lib/hob/native/generated.ex",
    "apps/hob/lib/hob/tailwind/palette.ex"
  ],
  # A file not parsed in time is left out without a word; the default is 5 seconds.
  parse_timeout: 60_000,
  # The same four aliases at the top of two modules aren't duplicated code.
  excluded_macros: [:alias]
}
