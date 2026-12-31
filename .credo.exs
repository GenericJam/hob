# Findings from before Credo looked at apps/ (2026-12-30, decisions/). New files are held to
# the default limits. Take a file off a list when you bring its functions under the limit;
# don't add one.
complex = [
  "apps/hob/examples/image_lab/support/image_lab.exs",
  "apps/hob/lib/hob/application/identity.ex",
  "apps/hob/lib/hob/element.ex",
  "apps/hob/lib/hob/inspector.ex",
  "apps/hob/lib/hob/inspector/flow.ex",
  "apps/hob/lib/hob/inspector/model.ex",
  "apps/hob/lib/hob/inspector/os_a11y.ex",
  "apps/hob/lib/hob/inspector/recorder.ex",
  "apps/hob/lib/hob/inspector/recording.ex",
  "apps/hob/lib/hob/inspector/trace.ex",
  "apps/hob/lib/hob/inspector/trace/viewer.ex",
  "apps/hob/lib/hob/stub.ex",
  "apps/hob/lib/hob/test.ex",
  "apps/hob/lib/hob/text/transaction.ex",
  "apps/hob/lib/hob/window_spec.ex",
  "apps/hob/lib/mix/tasks/hob.doctor.ex",
  "apps/hob/lib/mix/tasks/hob.icon.ex",
  "apps/hob/test/hob/inspector/controls_test.exs",
  "apps/hob/test/hob/inspector_test.exs",
  "apps/hob_dev/lib/hob/dev_server/launcher/app.ex",
  "apps/hob_dev/test/support/fake_app.exs",
  "apps/hob_native/lib/hob/native/precompiled.ex",
  "apps/hob_native/lib/hob/native/target.ex"
]

nested = [
  "apps/hob/examples/beam_control_room/support/ets_source.exs",
  "apps/hob/lib/hob/inspector.ex",
  "apps/hob/lib/hob/inspector/a11y.ex",
  "apps/hob/lib/hob/inspector/client.ex",
  "apps/hob/lib/hob/inspector/coverage.ex",
  "apps/hob/lib/hob/inspector/drawn.ex",
  "apps/hob/lib/hob/inspector/recorder.ex",
  "apps/hob/lib/hob/inspector/recording.ex",
  "apps/hob/lib/hob/inspector/trace/viewer.ex",
  "apps/hob/lib/hob/runtime.ex",
  "apps/hob/lib/hob/session.ex",
  "apps/hob/test/hob/inspector/controls_test.exs",
  "apps/hob/test/hob/inspector_test.exs",
  "apps/hob_dev/lib/hob/dev_server/smoke.ex",
  "apps/hob_dev/lib/mix/tasks/hob.monkey.ex",
  "apps/hob_native/lib/hob/native/precompiled.ex"
]

many_assertions = [
  "apps/hob/test/hob/inspector/controls_test.exs",
  "apps/hob/test/hob/inspector/trace_test.exs",
  "apps/hob/test/hob/inspector_test.exs",
  "apps/hob/test/hob/template_test.exs",
  "apps/hob_dev/test/e2e/crash_e2e_test.exs",
  "apps/hob_dev/test/e2e/smoke_e2e_test.exs",
  "apps/hob_native/test/e2e/hob/native/inspector_virtual_lists_test.exs",
  "apps/hob_native/test/e2e/hob/native/lifecycle_test.exs",
  "apps/hob_native/test/e2e/hob/native/screenshot_compare_test.exs",
  "apps/hob_native/test/e2e/hob/native/state_styles_test.exs",
  "test/hob/codegen/native/event_boundary_test.exs",
  "test/hob/codegen/native/schema_test.exs",
  "test/hob/codegen/native/test_boundary_test.exs",
  "test/hob/codegen/native/text_types_test.exs",
  "test/hob/codegen/native/window_test.exs"
]

%{
  configs: [
    %{
      name: "default",
      plugins: [{ExSlop, []}],
      # Credo leaves out a file it can't parse in time; the default is 5 seconds, too short
      # for inspector.ex on a busy machine.
      parse_timeout: 60_000,
      files: %{
        # A pattern that matches no file passes in Credo, so `mix ci.sources` checks them.
        included: [
          "mix.exs",
          "rustq.exs",
          "codegen/**/*.{ex,exs}",
          "config/**/*.{ex,exs}",
          "dev/**/*.{ex,exs}",
          "support/**/*.{ex,exs}",
          "test/**/*.{ex,exs}",
          "apps/*/mix.exs",
          "apps/*/lib/**/*.{ex,exs}",
          "apps/*/test/**/*.{ex,exs}",
          "apps/hob/examples/**/*.{ex,exs}"
        ],
        # Written by `mix rustq.gen` and `mix hob.tailwind.palette`.
        excluded: [
          "apps/hob/lib/hob/native/facade.ex",
          "apps/hob/lib/hob/native/generated.ex",
          "apps/hob/lib/hob/tailwind/palette.ex"
        ]
      },
      checks: [
        {Credo.Check.Design.AliasUsage, false},
        {Credo.Check.Refactor.CyclomaticComplexity, files: %{excluded: complex}},
        {Credo.Check.Refactor.Nesting, files: %{excluded: nested}},
        {Credo.Check.Refactor.Apply,
         files: %{
           excluded: [
             # dev/release_tools compiles this file without NativeWorkspace.
             "dev/hob/maintainer/release/inventory.ex",
             # FileSystem is an optional dependency: a direct call warns where it is absent.
             "apps/hob/lib/hob/dev/reload.ex",
             # Raises an ArithmeticError the type checker would otherwise see coming.
             "apps/hob/test/hob/stub_test.exs"
           ]
         }},
        {ExSlop.Check.Readability.NarratorDoc, false},
        # A test's lists are short, and `length(rows) == 12` says what it means.
        {ExSlop.Check.Refactor.LengthComparison,
         files: %{excluded: ["test/**/*.exs", "apps/*/test/**/*.exs"]}},
        {Jump.CredoChecks.AvoidFunctionLevelElse, []},
        {Jump.CredoChecks.AvoidLoggerConfigureInTest, []},
        {Jump.CredoChecks.TestHasNoAssertions, []},
        {Jump.CredoChecks.TooManyAssertions, files: %{excluded: many_assertions}},
        {Jump.CredoChecks.TopLevelAliasImportRequire, []},
        {Jump.CredoChecks.WeakAssertion, []},
        {Jump.CredoChecks.VacuousTest,
         files: %{
           # The check sees calls to functions, not the code under test here.
           excluded: [
             # ~HOB templates: compiling and running one is the call.
             "apps/hob/test/hob/template_test.exs",
             "apps/hob/test/hob/template/assigns_test.exs",
             "apps/hob/test/hob/template/components_test.exs",
             "apps/hob/test/hob/template/shapes_test.exs",
             "apps/hob_components/test/test/hob/ui/template_test.exs",
             "apps/hob_components/test/test/hob/ui/pan_zoom_test.exs",
             # The ~RGB and ~RGBA sigils.
             "apps/hob/test/hob/color_test.exs",
             # `inspect/1` on structs with an Inspect implementation of their own.
             "apps/hob/test/hob/inspect_test.exs",
             # Its own module named Application, taken for Elixir's.
             "apps/hob/test/hob/application/child_spec_test.exs",
             # Which functions Hob.Native and its backend export.
             "apps/hob_native/test/test/hob/native/backend_test.exs"
           ]
         }}
      ]
    }
  ]
}
