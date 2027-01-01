defmodule Hob.Native.BackendTest do
  use ExUnit.Case, async: true

  @moduletag :native

  test "generated lifecycle boundary starts and stops a native runtime" do
    assert Hob.Native.Backend.available?()
    assert {:ok, host} = Hob.Native.Backend.host_info()
    assert host in [:headless, :vanilla, :gpui_component]
    assert {:ok, runtime} = Hob.Native.Backend.start_runtime()
    assert {:ok, :ok} = Hob.Native.Backend.stop_runtime(runtime)
  end

  test "the loaded library describes its build and the file it was loaded from" do
    assert {:ok, build} = Hob.Native.Backend.native_build()
    # Hob.Native.NIF built it from source here, so it passed in its variant.
    assert build.variant =~ ~r/^(vanilla|gpui-component|desktop|native_test|headless)(-inspect)?$/
    assert build.profile in ["debug", "release"]
    assert File.regular?(build.path)
    assert Path.basename(build.path, Path.extname(build.path)) == "hob_nif_#{build.variant}"
    assert is_integer(build.modified)
    assert File.regular?(Path.join(build.source, "Cargo.toml"))
  end

  test "native events cross the boundary as structured maps" do
    assert {:ok, runtime} = Hob.Native.Backend.start_runtime()

    assert {:ok, :ok} =
             Hob.Native.Backend.inject_event(runtime, %{
               type: :click,
               window_id: 7,
               event: "save"
             })

    assert {:ok, [%{type: :click, window_id: 7, event: "save"}]} =
             Hob.Native.Backend.drain_events(runtime)

    assert {:ok, :ok} =
             Hob.Native.Backend.inject_event(runtime, %{
               type: :command,
               window_id: 7,
               event: "save"
             })

    assert {:ok, [%{type: :command, window_id: 7, event: "save"}]} =
             Hob.Native.Backend.drain_events(runtime)

    assert {:ok, :ok} =
             Hob.Native.Backend.inject_event(runtime, %{type: :window_closed, window_id: 7})

    assert {:ok, [%{type: :window_closed, window_id: 7}]} =
             Hob.Native.Backend.drain_events(runtime)

    assert {:ok, :ok} =
             Hob.Native.Backend.inject_event(runtime, %{
               type: :change,
               window_id: 7,
               event: "language_changed",
               value: nil
             })

    assert {:ok, [%{type: :change, window_id: 7, event: "language_changed", value: nil}]} =
             Hob.Native.Backend.drain_events(runtime)

    assert {:ok, :ok} =
             Hob.Native.Backend.inject_event(runtime, %{
               type: :keydown,
               window_id: 7,
               event: "key_pressed",
               value: "enter"
             })

    assert {:ok, [%{type: :keydown, window_id: 7, event: "key_pressed", value: "enter"}]} =
             Hob.Native.Backend.drain_events(runtime)
  end

  test "rejects unsupported native component themes" do
    Process.flag(:trap_exit, true)

    assert {:error, {:invalid_theme, :sepia}} = Hob.Display.Native.start_link(theme: :sepia)
  end

  test "a display given a wrong theme colour doesn't start and says which" do
    Process.flag(:trap_exit, true)

    assert {:error, {:invalid_theme_colors, "light: unknown colour :primry" <> _names}} =
             Hob.Display.Native.start_link(theme_colors: %{light: %{primry: 0}})
  end

  test "keeps low-level native lifecycle operations behind the backend adapter" do
    Code.ensure_loaded!(Hob.Native)
    Code.ensure_loaded!(Hob.Native.Backend)

    assert function_exported?(Hob.Native, :available?, 0)
    refute function_exported?(Hob.Native, :start_runtime, 0)

    assert function_exported?(Hob.Native.Backend, :decode_image, 1)
    assert function_exported?(Hob.Native.Backend, :host_info, 0)
    assert function_exported?(Hob.Native.Backend, :text_buffer_new, 3)
    assert function_exported?(Hob.Native.Backend, :text_buffer_snapshot, 1)
    assert function_exported?(Hob.Native.Backend, :text_buffer_transact, 2)
    assert function_exported?(Hob.Native.Backend, :text_buffer_undo, 2)
    assert function_exported?(Hob.Native.Backend, :text_buffer_redo, 2)
    assert function_exported?(Hob.Native.Backend, :open_window, 2)
    assert function_exported?(Hob.Native.Backend, :update_window, 3)
    assert function_exported?(Hob.Native.Backend, :close_window, 2)
    assert function_exported?(Hob.Native.Backend, :await_frame, 3)
    assert function_exported?(Hob.Native.Backend, :frame_token, 2)
    assert function_exported?(Hob.Native.Backend, :await_frame_after, 4)
    assert function_exported?(Hob.Native.Backend, :stop_runtime, 1)
    assert function_exported?(Hob.Native.Backend, :set_theme, 4)
  end
end
