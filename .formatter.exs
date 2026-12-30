# Used by "mix format" from the umbrella root.
[
  import_deps: [:stream_data],
  inputs: [
    "{mix,.formatter}.exs",
    "config/**/*.{ex,exs}",
    "apps/*/{lib,test,dev,codegen}/**/*.{ex,exs}",
    "{examples,test}/**/*.{ex,exs}"
  ]
]
