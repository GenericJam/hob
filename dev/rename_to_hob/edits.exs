# Text the rename makes untrue, rewritten, for dev/rename_to_hob.exs: the new path, and the
# text before and after. The tool reports an edit whose text it finds neither way.
%{
  "AGENTS.md" => [
    {"with its full history, and its modules are\nstill called `GPUI.*`. The plan is",
     "with its full history, renamed to hob.\nThe plan is"},
    {" Don't mix the rename with other changes.", ""},
    {"""
     These rules came with the fork. They still use `GPUI` names and `carascan`, the fork's branch;
     here the branch is `main`.
     """,
     """
     These rules came with the fork.
     """},
    {"Before pushing to `carascan` (or a PR)", "Before pushing to `main` (or a PR)"},
    {"""
     - Fork releases are tagged `v<upstream version>-carascan.N`, the coordinated version in
       every `mix.exs`; `GPUI.Native.NIF` downloads them from GenericJam/gpui releases. Steps:
       `apps/gpui/guides/deployment/native-builds.md`, "Fork releases".
     """,
     """
     - hob has no release yet. Releases are tagged `v<version>`, the coordinated version in
       every `mix.exs`; `Hob.Native.NIF` downloads them from GenericJam/hob releases. Steps:
       `apps/hob/guides/deployment/native-builds.md`, "Publishing a release".
     """},
    {"follow-up commit on `carascan` and", "follow-up commit on `main` and"}
  ],
  "CHANGELOG.md" => [
    {"# Changelog\n\n## Unreleased\n",
     """
     # Changelog

     ## Unreleased

     - The fork is hob now: modules are `Hob.*`, the sigil is `~HOB`, the apps and their
       configuration are `hob`, `hob_components`, `hob_native` and `hob_dev`, Mix tasks
       `mix hob.*`, environment variables `HOB_*`, runtime messages `{:hob, ...}` and
       `{:hob_reload, ...}`, and the cache folder `hob`. There are no aliases for the old
       names; `docs/porting-from-gpui.md` lists what an app changes. Versions start again at
       0.1.0-dev, and with no hob release yet the native library is always built from source.
     """}
  ],
  "README.md" => [
    {"""
     [elixir-crab/gpui](https://github.com/elixir-crab/gpui) with its full history. It works, and
     its modules are still called `GPUI.*`. To see it run, or to use it now, start with
     [the GPUI documentation](apps/gpui/guides/documentation.md).
     """,
     """
     [elixir-crab/gpui](https://github.com/elixir-crab/gpui) with its full history, renamed to
     `Hob.*`. It works. To see it run, or to use it now, start with
     [its documentation](apps/hob/guides/documentation.md); an app that uses the fork is moved
     with [Porting an app from the GPUI fork](docs/porting-from-gpui.md).
     """},
    {"| **Works today**, as `GPUI.*` |", "| **Works today** |"},
    {"| **Being built** | Everything below that says `Hob` |",
     "| **Being built** | Everything described below, `Hob.Window` included |"}
  ],
  "mix.exs" => [
    {"""
       # The carascan fork's coordinated version: the upstream release it is based on, then
       # `-carascan.N`, raised for each fork release (tag `v<version>`; see
       # apps/gpui/guides/deployment/native-builds.md, "Fork releases").
     """,
     """
       # The coordinated version of every app here (release tag `v<version>`; see
       # apps/hob/guides/deployment/native-builds.md, "Publishing a release").
     """}
  ],
  ".github/workflows/precompiled-nif.yml" => [
    {"""
     # The carascan fork's precompiled NIFs: every published variant (`vanilla`,
     # `gpui-component` and their development `-inspect` builds) for each target, built from
     # the fork's sources. A `v<version>` tag of a fork version (`0.2.0-carascan.N`) publishes
     # them on its GitHub release with their checksum manifest; a manual run builds them as
     # workflow artifacts only. The publish procedure is in
     # apps/gpui/guides/deployment/native-builds.md, "Fork releases".
     """,
     """
     # hob's precompiled NIFs: every published variant (`vanilla`, `gpui-component` and their
     # development `-inspect` builds) for each target. A `v<version>` tag publishes them on its
     # GitHub release with their checksum manifest; a manual run builds them as workflow
     # artifacts only. The publish procedure is in
     # apps/hob/guides/deployment/native-builds.md, "Publishing a release".
     """},
    {"tags: [\"v*-carascan.*\"]", "tags: [\"v*\"]"},
    {"if [ \"$GITHUB_REF_NAME\" != \"v$VERSION\" ] || [[ \"$VERSION\" != *-carascan.* ]]; then\n            echo \"::error::tag $GITHUB_REF_NAME must be v<fork version>; gpui_native is $VERSION\"",
     "if [ \"$GITHUB_REF_NAME\" != \"v$VERSION\" ] || [[ \"$VERSION\" == *-dev* ]]; then\n            echo \"::error::tag $GITHUB_REF_NAME must be v<version> without -dev; hob_native is $VERSION\""}
  ],
  "apps/hob_native/lib/hob/native/nif.ex" => [
    {"""
         # The carascan fork adds NIFs (set_fonts, set_menus, drag and drop…) that upstream's
         # artifacts lack, so it loads only its own releases (base_url below) and only for the
         # native sources they were built from (native-sources.sha256).
     """,
     """
         # A release's library is loaded only for the native sources it was built from
         # (native-sources.sha256): one built from others can lack NIFs this code calls.
     """}
  ],
  "apps/hob/guides/deployment/native-builds.md" => [
    {"The published `gpui_native` package owns the RustlerPrecompiled loader and two\nfixed, complete native hosts. `gpui` remains renderer-independent, while the\nseparately installed `gpui_components` package",
     "**Today every build compiles the native library from source, which needs Rust.** hob\nhas no release, and a `-dev` version never loads a precompiled library. Where this page\nspeaks of downloads, archives and Hex packages, it describes how releases will work.\n\nThe `hob_native` package owns the RustlerPrecompiled loader and two\nfixed, complete native hosts. `hob` remains renderer-independent, while the\nseparate `hob_components` package"},
    {"Published precompiled hosts target `x86_64",
     "The release workflow builds hosts for `x86_64"},
    {"A fork version tag `v0.2.0-carascan.N` builds every variant through",
     "hob has no release yet, so every build compiles from source. A version tag\n`v<version>` builds every variant through"},
    {"""
     ### Fork releases

     The fork's coordinated version is the upstream release it is based on, then
     `-carascan.N` (`0.2.0-carascan.1`), in the umbrella's and each app's `mix.exs`.
     `GPUI.Native.NIF` downloads from `https://github.com/GenericJam/gpui/releases/download/v<version>`.
     To publish one:

     1. on `carascan`, set the version (raise `N` past the last tag) in `mix.exs` and
     """,
     """
     ### Publishing a release

     The coordinated version is in the umbrella's and each app's `mix.exs`.
     `Hob.Native.NIF` downloads from `https://github.com/GenericJam/hob/releases/download/v<version>`.
     To publish one:

     1. on `main`, set the version (without `-dev`, and one that has no tag) in `mix.exs` and
     """},
    {"commit them to `carascan` in a follow-up commit",
     "commit them to `main` in a follow-up commit"},
    {"git push origin carascan", "git push origin main"},
    {"Dependencies on the `carascan` branch, or", "Dependencies on the `main` branch, or"},
    {"""
     checksums. A tag is never moved or recreated: a broken release is abandoned for the
     next `N`.

     Upstream's release checks apply before tagging too:
     """,
     """
     checksums. A tag is never moved or recreated: a broken release is abandoned for the
     next version.

     Before tagging, also run:
     """},
    {"The fork publishes no Hex packages.", "No Hex packages are published yet."}
  ],
  "apps/hob/README.md" => [
    {"""
     GPUI supports precompiled Linux, Apple silicon macOS,
     and x86-64 Windows hosts. See
     """,
     """
     It runs on x86-64 Linux, Apple silicon macOS and x86-64 Windows. There is no release
     yet: an app depends on the repository, and compiles the native library itself, with
     Rust. See
     """},
    {"| `gpui_native` | RustlerPrecompiled vanilla and `gpui-component` native hosts |",
     "| `hob_native` | The native library, with a vanilla and a `gpui-component` host |"},
    {"""
     RustQ runs only in the source umbrella. Generated Elixir and Rust are committed,
     and supported consumer targets download checksum-verified NIF archives through
     `RustlerPrecompiled`; consumer compilation does not run RustQ.
     """,
     """
     RustQ runs only in the source umbrella. Generated Elixir and Rust are committed, so
     an app's build doesn't run it.
     """},
    {"""
     For a renderer-independent application or remote server:

     ```elixir
     def deps do
       [
         {:gpui, "== 0.2.0"}
       ]
     end
     ```

     For a native application using conventional controls, `gpui_native` brings the
     matching `gpui` and `gpui_components` versions transitively:

     ```elixir
     def deps do
       [
         {:gpui_native, "== 0.2.0"}
       ]
     end
     ```
     """,
     """
     hob isn't on Hex yet. Depend on the repository, once for each of its packages; they
     name each other by version, so each needs `override: true`:

     ```elixir
     def deps do
       for app <- [:hob, :hob_components, :hob_native] do
         {app,
          git: "https://github.com/GenericJam/hob.git",
          branch: "main",
          subdir: "apps/\#{app}",
          override: true}
       end
     end
     ```

     With a checkout of hob next to the app, give `path: "../hob/apps/\#{app}"` instead of
     `git:`, `branch:` and `subdir:`.

     `hob_native` compiles its library from source. That needs Rust and the system's build
     tools, and takes several minutes the first time; `mix hob.doctor` says what is missing.
     A renderer-independent application or remote server needs only `:hob`, and no Rust.
     """},
    {"""
     - [API reference](https://hexdocs.pm/gpui/api-reference.html)
     """,
     """
     - API reference: `mix docs` in `apps/hob`
     """}
  ],
  "apps/hob_dev/README.md" => [
    {"(see the [inspector guide](https://hexdocs.pm/gpui/inspector.html)).\n- **`/`**",
     "(see the [inspector guide](https://github.com/GenericJam/hob/blob/main/apps/hob/guides/testing/inspector.md)).\n- **`/`**"},
    {"see \"Turning it on\" in the\n[inspector guide](https://hexdocs.pm/gpui/inspector.html)",
     "see \"Turning it on\" in the\n[inspector guide](https://github.com/GenericJam/hob/blob/main/apps/hob/guides/testing/inspector.md)"},
    {"\"Flows and smoke tests\" in the\n[inspector guide](https://hexdocs.pm/gpui/inspector.html)",
     "\"Flows and smoke tests\" in the\n[inspector guide](https://github.com/GenericJam/hob/blob/main/apps/hob/guides/testing/inspector.md)"},
    {"""
     Add it as a development dependency next to your GPUI dependency:

     ```elixir
     def deps do
       [
         {:gpui_native, "== 0.2.0"},
         {:gpui_dev, "== 0.2.0", only: :dev, runtime: false},
         # Only for `mix gpui.server` (its HTTP server); smoke, monkey and record need none.
         {:bandit, "~> 1.5", only: :dev}
       ]
     end
     ```
     """,
     """
     Add it as a development dependency next to your hob dependencies (see
     [hob's README](https://github.com/GenericJam/hob/blob/main/apps/hob/README.md)):

     ```elixir
     {:hob_dev,
      git: "https://github.com/GenericJam/hob.git",
      branch: "main",
      subdir: "apps/hob_dev",
      only: :dev,
      runtime: false},
     # Only for `mix hob.server` (its HTTP server); smoke, monkey and record need none.
     {:bandit, "~> 1.5", only: :dev}
     ```
     """}
  ],
  "apps/hob_components/README.md" => [
    {"[component guide](https://hexdocs.pm/gpui/components.html)",
     "[component guide](../hob/guides/ui/components.md)"}
  ],
  "apps/hob_native/README.md" => [
    {"""
     RustlerPrecompiled vanilla and `gpui-component` native hosts for GPUI. Consumer
     builds select one complete host and download a verified precompiled NIF; RustQ
     and Cargo are not required on supported targets.

     See the [native build guide](https://hexdocs.pm/gpui/native-builds.html).
     """,
     """
     hob's native library, with a vanilla and a `gpui-component` host. An app selects one
     complete host. hob has no release yet, so the library is compiled from source, which
     needs Rust; `mix hob.doctor` says what is missing. Once there are releases, supported
     targets can download a verified library instead.

     See the [native build guide](../hob/guides/deployment/native-builds.md).
     """}
  ],
  "apps/hob/guides/testing/inspector.md" => [
    {"""
     (`{:gpui_dev, "== <version>", only: :dev, runtime: false}` from Hex). Without it they
     """,
     """
     (or `git: "https://github.com/GenericJam/hob.git", branch: "main", subdir: "apps/hob_dev"`
     in place of the path). Without it they
     """},
    {"(a precompiled\n   install downloads the `-inspect` release archive)",
     "(once hob has\n   releases, a precompiled install downloads the `-inspect` archive)"}
  ],
  "apps/hob/guides/internals/platform-support.md" => [
    {"GPUI is a private, unreleased project. It has", "Hob is an unreleased project. It has"},
    {"""
     Apple silicon macOS and x86-64 Windows are precompiled targets with native
     build, artifact inspection, NIF loading, and runtime startup evidence. Windows
     """,
     """
     Apple silicon macOS and x86-64 Windows were precompiled targets of the GPUI fork, with
     native build, artifact inspection, NIF loading, and runtime startup evidence; hob has
     published no library yet. Windows
     """}
  ],
  "apps/hob/guides/documentation.md" => [
    {"The project is private and unreleased.", "The project is unreleased."}
  ]
}
