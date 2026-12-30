# Findings from before Credo looked at apps/ (2026-12-30, decisions/). New files are held to
# the default limits. Take a file off a list when you bring its functions under the limit;
# don't add one.
complex = [
  "apps/gpui/examples/image_lab/support/image_lab.exs",
  "apps/gpui/lib/gpui/application/identity.ex",
  "apps/gpui/lib/gpui/element.ex",
  "apps/gpui/lib/gpui/inspector.ex",
  "apps/gpui/lib/gpui/inspector/flow.ex",
  "apps/gpui/lib/gpui/inspector/model.ex",
  "apps/gpui/lib/gpui/inspector/os_a11y.ex",
  "apps/gpui/lib/gpui/inspector/recorder.ex",
  "apps/gpui/lib/gpui/inspector/recording.ex",
  "apps/gpui/lib/gpui/inspector/trace.ex",
  "apps/gpui/lib/gpui/inspector/trace/viewer.ex",
  "apps/gpui/lib/gpui/stub.ex",
  "apps/gpui/lib/gpui/test.ex",
  "apps/gpui/lib/gpui/text/transaction.ex",
  "apps/gpui/lib/gpui/window_spec.ex",
  "apps/gpui/lib/mix/tasks/gpui.doctor.ex",
  "apps/gpui/lib/mix/tasks/gpui.icon.ex",
  "apps/gpui/test/gpui/inspector/controls_test.exs",
  "apps/gpui/test/gpui/inspector_test.exs",
  "apps/gpui_dev/lib/gpui/dev_server/launcher/app.ex",
  "apps/gpui_dev/test/support/fake_app.exs",
  "apps/gpui_native/lib/gpui/native/precompiled.ex",
  "apps/gpui_native/lib/gpui/native/target.ex"
]

nested = [
  "apps/gpui/examples/beam_control_room/support/ets_source.exs",
  "apps/gpui/lib/gpui/inspector.ex",
  "apps/gpui/lib/gpui/inspector/a11y.ex",
  "apps/gpui/lib/gpui/inspector/client.ex",
  "apps/gpui/lib/gpui/inspector/coverage.ex",
  "apps/gpui/lib/gpui/inspector/drawn.ex",
  "apps/gpui/lib/gpui/inspector/recorder.ex",
  "apps/gpui/lib/gpui/inspector/recording.ex",
  "apps/gpui/lib/gpui/inspector/trace/viewer.ex",
  "apps/gpui/lib/gpui/runtime.ex",
  "apps/gpui/lib/gpui/session.ex",
  "apps/gpui/test/gpui/inspector/controls_test.exs",
  "apps/gpui/test/gpui/inspector_test.exs",
  "apps/gpui_dev/lib/gpui/dev_server/smoke.ex",
  "apps/gpui_dev/lib/mix/tasks/gpui.monkey.ex",
  "apps/gpui_native/lib/gpui/native/precompiled.ex"
]

many_assertions = [
  "apps/gpui/test/gpui/inspector/controls_test.exs",
  "apps/gpui/test/gpui/inspector/trace_test.exs",
  "apps/gpui/test/gpui/inspector_test.exs",
  "apps/gpui/test/gpui/template_test.exs",
  "apps/gpui_dev/test/e2e/crash_e2e_test.exs",
  "apps/gpui_dev/test/e2e/smoke_e2e_test.exs",
  "apps/gpui_native/test/e2e/gpui/native/inspector_virtual_lists_test.exs",
  "apps/gpui_native/test/e2e/gpui/native/lifecycle_test.exs",
  "apps/gpui_native/test/e2e/gpui/native/screenshot_compare_test.exs",
  "apps/gpui_native/test/e2e/gpui/native/state_styles_test.exs",
  "test/gpui/codegen/native/event_boundary_test.exs",
  "test/gpui/codegen/native/schema_test.exs",
  "test/gpui/codegen/native/test_boundary_test.exs",
  "test/gpui/codegen/native/text_types_test.exs",
  "test/gpui/codegen/native/window_test.exs"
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
          "apps/gpui/examples/**/*.{ex,exs}"
        ],
        # Written by `mix rustq.gen` and `mix gpui.tailwind.palette`.
        excluded: [
          "apps/gpui/lib/gpui/native/facade.ex",
          "apps/gpui/lib/gpui/native/generated.ex",
          "apps/gpui/lib/gpui/tailwind/palette.ex"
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
             "dev/gpui/maintainer/release/inventory.ex",
             # FileSystem is an optional dependency: a direct call warns where it is absent.
             "apps/gpui/lib/gpui/dev/reload.ex",
             # Raises an ArithmeticError the type checker would otherwise see coming.
             "apps/gpui/test/gpui/stub_test.exs"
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
             # ~GPUI templates: compiling and running one is the call.
             "apps/gpui/test/gpui/template_test.exs",
             "apps/gpui/test/gpui/template/components_test.exs",
             "apps/gpui_components/test/test/gpui/ui/pan_zoom_test.exs",
             # The ~RGB and ~RGBA sigils.
             "apps/gpui/test/gpui/color_test.exs",
             # `inspect/1` on structs with an Inspect implementation of their own.
             "apps/gpui/test/gpui/inspect_test.exs",
             # Its own module named Application, taken for Elixir's.
             "apps/gpui/test/gpui/application/child_spec_test.exs",
             # Which functions GPUI.Native and its backend export.
             "apps/gpui_native/test/test/gpui/native/backend_test.exs"
           ]
         }}
      ]
    }
  ]
}
