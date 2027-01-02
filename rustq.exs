use RustQ.Config

alias RustQ.Meta.AST, as: MetaAST
alias RustQ.Rustler.Atom, as: RustlerAtom
alias RustQ.Rustler.Nif

# Each of hob's modules that the generator asks, from its source: as they were last compiled they may be those of
# another branch.
require_file("apps/hob/lib/hob/schema/extension.ex")
require_file("apps/hob/lib/hob/schema/component.ex")
require_file("apps/hob/lib/hob/schema/component/docs.ex")
require_file("apps/hob/lib/hob/schema/resource.ex")
require_file("apps/hob/lib/hob/schema/style.ex")
require_file("apps/hob/lib/hob/event/tag.ex")
require_file("apps/hob/lib/hob/schema/registry.ex")
require_file("apps/hob/lib/hob/schema/provider.ex")
require_file("apps/hob/lib/hob/accessibility.ex")
require_file("apps/hob/lib/hob/text/position.ex")
require_file("apps/hob/lib/hob/text/range.ex")
require_file("apps/hob/lib/hob/text/selection.ex")
require_file("apps/hob/lib/hob/text/rich_run.ex")
require_file("apps/hob/lib/hob/schema/core.ex")
require_file("apps/hob/lib/hob/schema/surfaces.ex")
require_file("apps/hob_components/lib/hob/components/schema_declarations.ex")
require_file("apps/hob_components/lib/hob/components/native_contract.ex")
require_file("apps/hob/lib/hob/schema.ex")
require_file("apps/hob_components/lib/hob/components/schema.ex")
require_file("apps/hob/lib/hob/tailwind/palette.ex")
require_file("apps/hob/lib/hob/tailwind.ex")
require_file("codegen/hob/codegen/native/host.ex")
require_file("apps/hob/lib/hob/transfer/payload.ex")
require_file("apps/hob/lib/hob/transfer/event.ex")
require_file("apps/hob/lib/hob/event.ex")
require_file("codegen/hob/codegen/native/accessibility/definitions.ex")
require_file("codegen/hob/codegen/native/accessibility.ex")
require_file("codegen/hob/codegen/native/boundary.ex")
require_file("codegen/hob/codegen/native/component_contracts.ex")
require_file("codegen/hob/codegen/native/component_host_contract/definitions.ex")
require_file("codegen/hob/codegen/native/component_host_contract.ex")
require_file("codegen/hob/codegen/native/slider.ex")
require_file("codegen/hob/codegen/native/component_adapters.ex")
require_file("codegen/hob/codegen/native/component_event_transport.ex")
require_file("codegen/hob/codegen/native/component_nodes.ex")
require_file("codegen/hob/codegen/native/core_style.ex")
require_file("codegen/hob/codegen/native/core_style_application.ex")
require_file("codegen/hob/codegen/native/component/macros.ex")
require_file("codegen/hob/codegen/native/components.ex")
require_file("codegen/hob/codegen/native/decoder.ex")
require_file("codegen/hob/codegen/native/disabled_window.ex")
require_file("codegen/hob/codegen/native/dispatch/definitions.ex")
require_file("codegen/hob/codegen/native/dispatch.ex")
require_file("codegen/hob/codegen/native/elements.ex")
require_file("codegen/hob/codegen/native/event_boundary/definitions.ex")
require_file("codegen/hob/codegen/native/event_boundary.ex")
require_file("codegen/hob/codegen/native/event/definitions.ex")
require_file("codegen/hob/codegen/native/event/contract.ex")
require_file("codegen/hob/codegen/native/event/payloads.ex")
require_file("codegen/hob/codegen/native/event/geometry.ex")
require_file("codegen/hob/codegen/native/events.ex")
require_file("codegen/hob/codegen/native/extensions.ex")
require_file("codegen/hob/codegen/native/style/definitions.ex")
require_file("codegen/hob/codegen/native/style.ex")
require_file("codegen/hob/codegen/native/style_adapter.ex")
require_file("codegen/hob/codegen/native/test_operations.ex")
require_file("codegen/hob/codegen/native/test_boundary.ex")
require_file("codegen/hob/codegen/native/text_boundary.ex")
require_file("codegen/hob/codegen/native/text_types.ex")
require_file("codegen/hob/codegen/native/text_conversions.ex")
require_file("codegen/hob/codegen/native/window.ex")
require_file("codegen/hob/codegen/native/atoms.ex")
require_file("codegen/hob/codegen/native/resource/definitions.ex")
require_file("codegen/hob/codegen/native/resources.ex")
require_file("codegen/hob/codegen/native/resource_boundary.ex")
require_file("codegen/hob/codegen/native/disabled_resource_boundary.ex")
require_file("codegen/hob/codegen/native/rusty.ex")
require_file("codegen/hob/codegen/native/runtime_boundary.ex")
require_file("codegen/hob/codegen/native/renderers.ex")
require_file("codegen/hob/codegen/native/renderer_dispatch/definitions.ex")
require_file("codegen/hob/codegen/native/renderer_dispatch.ex")
require_file("codegen/hob/codegen/native/registry/definitions.ex")
require_file("codegen/hob/codegen/native/registry.ex")
require_file("codegen/hob/codegen/native/schema_type/macros.ex")
require_file("codegen/hob/codegen/native/schema_types.ex")
require_file("codegen/hob/codegen/native/schema.ex")
require_file("codegen/hob/codegen/native/vanilla/definitions.ex")
require_file("codegen/hob/codegen/native/vanilla/schema_types.ex")
require_file("codegen/hob/codegen/native/vanilla/dispatch.ex")
require_file("codegen/hob/codegen/native/vanilla/registry.ex")
require_file("codegen/hob/codegen/native/vanilla/renderer_dispatch.ex")
require_file("codegen/hob/codegen/native/projections.ex")

rust "native-component-event-transport",
     "apps/hob_native/native/src/generated/component_event_transport.rs" do
  Hob.Codegen.Native.ComponentEventTransport.items()
end

rust "native-component-adapters", "apps/hob_native/native/src/generated/component_adapters.rs" do
  Hob.Codegen.Native.ComponentAdapters.items()
end

rust "apps/hob_native/native/src/generated/atoms.rs" do
  RustlerAtom.declaration(Hob.Codegen.Native.Atoms.all())
end

rust "apps/hob_native/native/src/generated/disabled_window.rs" do
  RustQ.Native.items(Hob.Codegen.Native.DisabledWindow)
end

rust "native-style-adapter", "apps/hob_native/native/src/generated/style_adapter.rs" do
  Hob.Codegen.Native.StyleAdapter.items()
end

rust "apps/hob_native/native/src/generated/test_operations.rs" do
  Hob.Codegen.Native.TestOperations.items()
end

rust "apps/hob_native/native/src/generated/test_boundary.rs" do
  RustQ.Native.items(Hob.Codegen.Native.TestBoundary)
end

rust "apps/hob_native/native/src/generated/text_boundary.rs" do
  RustQ.Native.items(Hob.Codegen.Native.TextBoundary)
end

rust "apps/hob_native/native/src/generated/text_conversions.rs" do
  Hob.Codegen.Native.TextConversions.items()
end

rust "apps/hob_native/native/src/generated/text_types.rs" do
  Hob.Codegen.Native.TextTypes.items()
end

rust "apps/hob_native/native/src/generated/window.rs" do
  RustQ.Native.items(Hob.Codegen.Native.Window)
end

rust "apps/hob_native/native/src/generated/resources.rs" do
  Hob.Codegen.Native.Resources.items()
end

rust "apps/hob_native/native/src/generated/resource_boundary.rs" do
  RustQ.Native.items(Hob.Codegen.Native.ResourceBoundary)
end

rust "apps/hob_native/native/src/generated/disabled_resource_boundary.rs" do
  RustQ.Native.items(Hob.Codegen.Native.DisabledResourceBoundary)
end

rust "apps/hob_native/native/src/generated/extensions.rs" do
  Hob.Codegen.Native.Extensions.items()
end

rust "apps/hob_native/native/src/generated/event_contract.rs" do
  Hob.Codegen.Native.Event.Contract.items()
end

rust "apps/hob_native/native/src/generated/event_payloads.rs" do
  Hob.Codegen.Native.Event.Payloads.items()
end

rust "apps/hob_native/native/src/generated/event_geometry.rs" do
  Hob.Codegen.Native.Event.Geometry.items()
end

rust "apps/hob_native/native/src/generated/events.rs" do
  Hob.Codegen.Native.Events.items()
end

rust "apps/hob_native/native/src/generated/event_boundary.rs" do
  RustQ.Native.items(Hob.Codegen.Native.EventBoundary)
end

rust "apps/hob_native/native/src/generated/runtime_boundary.rs" do
  RustQ.Native.items(Hob.Codegen.Native.RuntimeBoundary)
end

rust "apps/hob_native/native/src/generated/rusty.rs" do
  RustQ.Native.items(Hob.Codegen.Native.Rusty)
end

rust "hob-core-style", "apps/hob/native/src/generated/style.rs" do
  Hob.Codegen.Native.CoreStyle.items()
end

rust "hob-core-style-application", "apps/hob/native/src/generated/style_application.rs" do
  Hob.Codegen.Native.CoreStyleApplication.items()
end

rust "vanilla-schema", "apps/hob/native/src/generated/schema.rs" do
  Hob.Codegen.Native.Projections.schema_items(:vanilla)
end

rust "vanilla-component-registry", "apps/hob/native/src/generated/component_registry.rs" do
  Hob.Codegen.Native.Projections.registry_items(:vanilla)
end

rust "gpui-component-host-contract",
     "apps/hob_components/native/src/generated/host_contract.rs" do
  Hob.Codegen.Native.ComponentHostContract.items()
end

rust "gpui-component-slider", "apps/hob_components/native/src/generated/slider.rs" do
  MetaAST.functions(Hob.Codegen.Native.Slider)
end

rust "gpui-component-nodes", "apps/hob_components/native/src/generated/nodes.rs" do
  Hob.Codegen.Native.ComponentNodes.items()
end

rust "gpui-component-schema", "apps/hob_components/native/src/generated/schema.rs" do
  Hob.Codegen.Native.Projections.schema_items(:gpui_component)
end

rust "gpui-component-registry",
     "apps/hob_components/native/src/generated/component_registry.rs" do
  Hob.Codegen.Native.Projections.registry_items(:gpui_component)
end

rust "vanilla-native-schema", "apps/hob_native/native/src/generated/vanilla_schema.rs" do
  Hob.Codegen.Native.Projections.schema_items(:vanilla)
end

rust "vanilla-native-component-registry",
     "apps/hob_native/native/src/generated/vanilla_component_registry.rs" do
  Hob.Codegen.Native.Projections.registry_items(:vanilla)
end

rust "native-schema", "apps/hob_native/native/src/generated/schema.rs" do
  Hob.Codegen.Native.Schema.items()
end

rust "component-registry", "apps/hob_native/native/src/generated/component_registry.rs" do
  Hob.Codegen.Native.Schema.registry_items()
end

generate "native-test-facade", "apps/hob/lib/hob/native/test_driver.ex" do
  content(Hob.Codegen.Native.Boundary.native_test_facade_source())
end

generate "native-stubs", "apps/hob/lib/hob/native/generated.ex" do
  rusty_functions =
    Hob.Codegen.Native.Rusty
    |> RustQ.Native.items()
    |> Enum.flat_map(fn
      %RustQ.Rust.AST.Function{name: name} = function
      when name in [:decode_image, :decode_image_thumbnail] ->
        [function]

      _item ->
        []
    end)

  generated =
    Nif.stubs_from_functions(
      Enum.map(rusty_functions, &{&1.name, &1}) ++
        [
          text_buffer_new: MetaAST.function!(Hob.Codegen.Native.TextBoundary, :text_buffer_new),
          text_buffer_snapshot:
            MetaAST.function!(Hob.Codegen.Native.TextBoundary, :text_buffer_snapshot),
          text_buffer_transact:
            MetaAST.function!(Hob.Codegen.Native.TextBoundary, :text_buffer_transact),
          text_buffer_undo: MetaAST.function!(Hob.Codegen.Native.TextBoundary, :text_buffer_undo),
          text_buffer_redo: MetaAST.function!(Hob.Codegen.Native.TextBoundary, :text_buffer_redo),
          host_info: MetaAST.function!(Hob.Codegen.Native.RuntimeBoundary, :host_info),
          native_build: MetaAST.function!(Hob.Codegen.Native.RuntimeBoundary, :native_build),
          set_app_identity:
            MetaAST.function!(Hob.Codegen.Native.RuntimeBoundary, :set_app_identity),
          set_app_icon: MetaAST.function!(Hob.Codegen.Native.RuntimeBoundary, :set_app_icon),
          check_app_icon: MetaAST.function!(Hob.Codegen.Native.RuntimeBoundary, :check_app_icon),
          package_app_icon:
            MetaAST.function!(Hob.Codegen.Native.RuntimeBoundary, :package_app_icon),
          start_runtime: MetaAST.function!(Hob.Codegen.Native.RuntimeBoundary, :start_runtime),
          stop_runtime: MetaAST.function!(Hob.Codegen.Native.RuntimeBoundary, :stop_runtime),
          open_window: MetaAST.function!(Hob.Codegen.Native.Window, :open_window),
          update_window: MetaAST.function!(Hob.Codegen.Native.Window, :update_window),
          close_window: MetaAST.function!(Hob.Codegen.Native.Window, :close_window),
          await_frame: MetaAST.function!(Hob.Codegen.Native.Window, :await_frame),
          frame_token: MetaAST.function!(Hob.Codegen.Native.Window, :frame_token),
          await_frame_after: MetaAST.function!(Hob.Codegen.Native.Window, :await_frame_after),
          set_theme: MetaAST.function!(Hob.Codegen.Native.Window, :set_theme),
          app_theme: MetaAST.function!(Hob.Codegen.Native.Window, :app_theme),
          app_theme_drawn: MetaAST.function!(Hob.Codegen.Native.Window, :app_theme_drawn),
          set_fonts: MetaAST.function!(Hob.Codegen.Native.Window, :set_fonts),
          set_ui_scale: MetaAST.function!(Hob.Codegen.Native.Window, :set_ui_scale),
          set_menus: MetaAST.function!(Hob.Codegen.Native.Window, :set_menus),
          activate_window: MetaAST.function!(Hob.Codegen.Native.Window, :activate_window),
          request_window_attention:
            MetaAST.function!(Hob.Codegen.Native.Window, :request_window_attention),
          announce: MetaAST.function!(Hob.Codegen.Native.Window, :announce),
          prompt_path: MetaAST.function!(Hob.Codegen.Native.Window, :prompt_path),
          system_open: MetaAST.function!(Hob.Codegen.Native.Window, :system_open),
          inspect_layout: MetaAST.function!(Hob.Codegen.Native.Window, :inspect_layout),
          inject_input: MetaAST.function!(Hob.Codegen.Native.Window, :inject_input),
          inspect_window: MetaAST.function!(Hob.Codegen.Native.Window, :inspect_window),
          capture_window: MetaAST.function!(Hob.Codegen.Native.Window, :capture_window),
          clock: MetaAST.function!(Hob.Codegen.Native.Window, :clock),
          text_scale: MetaAST.function!(Hob.Codegen.Native.Window, :text_scale),
          capture_support: MetaAST.function!(Hob.Codegen.Native.Window, :capture_support),
          appearance: MetaAST.function!(Hob.Codegen.Native.Window, :appearance),
          clipboard: MetaAST.function!(Hob.Codegen.Native.Window, :clipboard),
          frame_times: MetaAST.function!(Hob.Codegen.Native.Window, :frame_times),
          test_crash: MetaAST.function!(Hob.Codegen.Native.Window, :test_crash),
          observe_input: MetaAST.function!(Hob.Codegen.Native.Window, :observe_input),
          os_accessibility: MetaAST.function!(Hob.Codegen.Native.Window, :os_accessibility),
          window_process_open: MetaAST.function!(Hob.Codegen.Native.Window, :window_process_open),
          window_process_displays:
            MetaAST.function!(Hob.Codegen.Native.Window, :window_process_displays),
          window_process_update:
            MetaAST.function!(Hob.Codegen.Native.Window, :window_process_update),
          window_process_drain:
            MetaAST.function!(Hob.Codegen.Native.Window, :window_process_drain),
          window_process_focus:
            MetaAST.function!(Hob.Codegen.Native.Window, :window_process_focus),
          window_process_focus_element:
            MetaAST.function!(Hob.Codegen.Native.Window, :window_process_focus_element),
          window_process_quit_answer:
            MetaAST.function!(Hob.Codegen.Native.Window, :window_process_quit_answer),
          window_process_ask_for_paths:
            MetaAST.function!(Hob.Codegen.Native.Window, :window_process_ask_for_paths),
          window_process_open_external:
            MetaAST.function!(Hob.Codegen.Native.Window, :window_process_open_external),
          window_process_announce:
            MetaAST.function!(Hob.Codegen.Native.Window, :window_process_announce),
          window_process_question:
            MetaAST.function!(Hob.Codegen.Native.Window, :window_process_question),
          window_process_follow_focus:
            MetaAST.function!(Hob.Codegen.Native.Window, :window_process_follow_focus),
          window_process_keep: MetaAST.function!(Hob.Codegen.Native.Window, :window_process_keep),
          window_process_ui_scale:
            MetaAST.function!(Hob.Codegen.Native.Window, :window_process_ui_scale),
          window_process_close:
            MetaAST.function!(Hob.Codegen.Native.Window, :window_process_close),
          window_process_runtime:
            MetaAST.function!(Hob.Codegen.Native.Window, :window_process_runtime),
          window_process_generation:
            MetaAST.function!(Hob.Codegen.Native.Window, :window_process_generation),
          window_process_dropped:
            MetaAST.function!(Hob.Codegen.Native.Window, :window_process_dropped),
          put_resource: MetaAST.function!(Hob.Codegen.Native.ResourceBoundary, :put_resource),
          drop_resource: MetaAST.function!(Hob.Codegen.Native.ResourceBoundary, :drop_resource),
          picture_new: MetaAST.function!(Hob.Codegen.Native.ResourceBoundary, :picture_new),
          picture_decode: MetaAST.function!(Hob.Codegen.Native.ResourceBoundary, :picture_decode),
          picture_memory: MetaAST.function!(Hob.Codegen.Native.ResourceBoundary, :picture_memory),
          stream_open: MetaAST.function!(Hob.Codegen.Native.ResourceBoundary, :stream_open),
          stream_open_shared:
            MetaAST.function!(Hob.Codegen.Native.ResourceBoundary, :stream_open_shared),
          stream_push: MetaAST.function!(Hob.Codegen.Native.ResourceBoundary, :stream_push),
          stream_close: MetaAST.function!(Hob.Codegen.Native.ResourceBoundary, :stream_close),
          stream_stats: MetaAST.function!(Hob.Codegen.Native.ResourceBoundary, :stream_stats),
          stream_await: MetaAST.function!(Hob.Codegen.Native.ResourceBoundary, :stream_await),
          drain_events: MetaAST.function!(Hob.Codegen.Native.EventBoundary, :drain_events),
          inject_event: MetaAST.function!(Hob.Codegen.Native.EventBoundary, :inject_event),
          native_test_start:
            MetaAST.function!(Hob.Codegen.Native.TestBoundary, :native_test_start),
          native_test_render:
            MetaAST.function!(Hob.Codegen.Native.TestBoundary, :native_test_render),
          native_test_resize:
            MetaAST.function!(Hob.Codegen.Native.TestBoundary, :native_test_resize),
          native_test_theme:
            MetaAST.function!(Hob.Codegen.Native.TestBoundary, :native_test_theme),
          native_test_bounds:
            MetaAST.function!(Hob.Codegen.Native.TestBoundary, :native_test_bounds),
          native_test_focus:
            MetaAST.function!(Hob.Codegen.Native.TestBoundary, :native_test_focus),
          native_test_click:
            MetaAST.function!(Hob.Codegen.Native.TestBoundary, :native_test_click),
          native_test_hover:
            MetaAST.function!(Hob.Codegen.Native.TestBoundary, :native_test_hover),
          native_test_drag: MetaAST.function!(Hob.Codegen.Native.TestBoundary, :native_test_drag),
          native_test_click_at:
            MetaAST.function!(Hob.Codegen.Native.TestBoundary, :native_test_click_at),
          native_test_scroll:
            MetaAST.function!(Hob.Codegen.Native.TestBoundary, :native_test_scroll),
          native_test_input:
            MetaAST.function!(Hob.Codegen.Native.TestBoundary, :native_test_input),
          native_test_key: MetaAST.function!(Hob.Codegen.Native.TestBoundary, :native_test_key),
          native_test_advance:
            MetaAST.function!(Hob.Codegen.Native.TestBoundary, :native_test_advance),
          native_test_idle: MetaAST.function!(Hob.Codegen.Native.TestBoundary, :native_test_idle),
          native_test_events:
            MetaAST.function!(Hob.Codegen.Native.TestBoundary, :native_test_events),
          native_test_accessibility:
            MetaAST.function!(Hob.Codegen.Native.TestBoundary, :native_test_accessibility),
          native_test_stop: MetaAST.function!(Hob.Codegen.Native.TestBoundary, :native_test_stop)
        ],
      Hob.Native.Generated
    )

  content(
    Hob.Codegen.Native.Boundary.document_generated_module(
      generated,
      "Generated Rustler NIF declarations loaded by Hob.Native.NIF."
    )
  )
end

generate "native-facade", "apps/hob/lib/hob/native/facade.ex" do
  content(
    Hob.Codegen.Native.Boundary.native_facade_source(
      File.read!("apps/hob/lib/hob/native/generated.ex")
    )
  )
end
