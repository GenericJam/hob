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
       names. Versions start again at 0.1.0-dev, and with no hob release yet the native
       library is always built from source.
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
     [its documentation](apps/hob/guides/documentation.md).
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
     "if [ \"$GITHUB_REF_NAME\" != \"v$VERSION\" ]; then\n            echo \"::error::tag $GITHUB_REF_NAME must be v<version>; hob_native is $VERSION\""}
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

     1. on `main`, set the version (one that has no tag) in `mix.exs` and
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
  "apps/hob_native/test/test/hob/native/precompiled_test.exs" => [
    {"String.replace(@artifact, \"carascan.1\", \"carascan.2\")",
     "String.replace(@artifact, \"0.1.0-dev\", \"0.1.0\")"}
  ]
}
