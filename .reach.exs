[
  layers: [
    domain: [
      "Hob",
      "Hob.Application",
      "Hob.Component",
      "Hob.Element",
      "Hob.Element.*",
      "Hob.Event",
      "Hob.Event.*",
      "Hob.HTMLEngine",
      "Hob.Inspect",
      "Hob.Raster",
      "Hob.ResourceRef",
      "Hob.Schema",
      "Hob.Schema.*",
      "Hob.Snapshot",
      "Hob.Tailwind",
      "Hob.Template",
      "Hob.View",
      "Hob.WindowSpec"
    ],
    session: ["Hob.Session"],
    display: ["Hob.Display", "Hob.Display.*"],
    runtime: ["Hob.Runtime"],
    remote: ["Hob.Remote", "Hob.Remote.*"],
    native: ["Hob.Native", "Hob.Native.*"]
  ],
  deps: [
    forbidden: [
      {:domain, :session},
      {:domain, :display},
      {:domain, :runtime},
      {:domain, :remote},
      {:domain, :native},
      {:session, :display},
      {:session, :runtime},
      {:session, :remote},
      {:session, :native},
      {:display, :runtime},
      {:display, :remote},
      {:native, :session},
      {:native, :display},
      {:native, :runtime},
      {:native, :remote}
    ]
  ],
  # Reach's own roots leave out codegen/ and dev/. File globs, as for ExDNA: a glob that
  # matches directories analyses nothing. `mix ci.sources` guards both.
  checks: [
    source_paths: [
      "apps/*/lib/**/*.ex",
      "apps/hob_dev/test/support/**/*.ex",
      "codegen/**/*.ex",
      "dev/**/*.ex"
    ]
  ],
  smells: [strict: true]
]
