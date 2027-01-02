defmodule Hob.Native.Facade do
  @moduledoc "Generated native boundary delegates used by Hob.Native."
  defmacro __using__(_opts) do
    quote do
      def decode_image(_bytes) do
        apply(Hob.Native.Backend.module(), :decode_image, [_bytes])
      end

      def decode_image_thumbnail(_bytes, _max_width, _max_height) do
        apply(Hob.Native.Backend.module(), :decode_image_thumbnail, [
          _bytes,
          _max_width,
          _max_height
        ])
      end

      def text_buffer_new(_text, _revision, _selections) do
        apply(Hob.Native.Backend.module(), :text_buffer_new, [_text, _revision, _selections])
      end

      def text_buffer_snapshot(_buffer) do
        apply(Hob.Native.Backend.module(), :text_buffer_snapshot, [_buffer])
      end

      def text_buffer_transact(_buffer, _transaction) do
        apply(Hob.Native.Backend.module(), :text_buffer_transact, [_buffer, _transaction])
      end

      def text_buffer_undo(_buffer, _base_revision) do
        apply(Hob.Native.Backend.module(), :text_buffer_undo, [_buffer, _base_revision])
      end

      def text_buffer_redo(_buffer, _base_revision) do
        apply(Hob.Native.Backend.module(), :text_buffer_redo, [_buffer, _base_revision])
      end

      def host_info() do
        apply(Hob.Native.Backend.module(), :host_info, [])
      end

      def native_build() do
        apply(Hob.Native.Backend.module(), :native_build, [])
      end

      def set_app_identity(_identifier, _name) do
        apply(Hob.Native.Backend.module(), :set_app_identity, [_identifier, _name])
      end

      def set_app_icon(_paths, _small_path) do
        apply(Hob.Native.Backend.module(), :set_app_icon, [_paths, _small_path])
      end

      def check_app_icon(_path) do
        apply(Hob.Native.Backend.module(), :check_app_icon, [_path])
      end

      def package_app_icon(_path, _small_path) do
        apply(Hob.Native.Backend.module(), :package_app_icon, [_path, _small_path])
      end

      def start_runtime() do
        apply(Hob.Native.Backend.module(), :start_runtime, [])
      end

      def stop_runtime(_runtime) do
        apply(Hob.Native.Backend.module(), :stop_runtime, [_runtime])
      end

      def open_window(_runtime, _window) do
        apply(Hob.Native.Backend.module(), :open_window, [_runtime, _window])
      end

      def update_window(_runtime, _window_id, _tree) do
        apply(Hob.Native.Backend.module(), :update_window, [_runtime, _window_id, _tree])
      end

      def close_window(_runtime, _window_id) do
        apply(Hob.Native.Backend.module(), :close_window, [_runtime, _window_id])
      end

      def await_frame(_runtime, _window_id, _timeout_ms) do
        apply(Hob.Native.Backend.module(), :await_frame, [_runtime, _window_id, _timeout_ms])
      end

      def frame_token(_runtime, _window_id) do
        apply(Hob.Native.Backend.module(), :frame_token, [_runtime, _window_id])
      end

      def await_frame_after(_runtime, _window_id, _generation, _timeout_ms) do
        apply(Hob.Native.Backend.module(), :await_frame_after, [
          _runtime,
          _window_id,
          _generation,
          _timeout_ms
        ])
      end

      def set_theme(_runtime, _mode, _colors, _overlay_opacity) do
        apply(Hob.Native.Backend.module(), :set_theme, [
          _runtime,
          _mode,
          _colors,
          _overlay_opacity
        ])
      end

      def app_theme(_appearance, _light, _dark) do
        apply(Hob.Native.Backend.module(), :app_theme, [_appearance, _light, _dark])
      end

      def app_theme_drawn() do
        apply(Hob.Native.Backend.module(), :app_theme_drawn, [])
      end

      def set_fonts(_runtime, _paths, _family) do
        apply(Hob.Native.Backend.module(), :set_fonts, [_runtime, _paths, _family])
      end

      def set_ui_scale(_runtime, _scale) do
        apply(Hob.Native.Backend.module(), :set_ui_scale, [_runtime, _scale])
      end

      def set_menus(_runtime, _lines) do
        apply(Hob.Native.Backend.module(), :set_menus, [_runtime, _lines])
      end

      def activate_window(_runtime, _window_id) do
        apply(Hob.Native.Backend.module(), :activate_window, [_runtime, _window_id])
      end

      def request_window_attention(_runtime, _window_id) do
        apply(Hob.Native.Backend.module(), :request_window_attention, [_runtime, _window_id])
      end

      def announce(_runtime, _window_id, _text, _politeness) do
        apply(Hob.Native.Backend.module(), :announce, [_runtime, _window_id, _text, _politeness])
      end

      def prompt_path(_runtime, _window_id, _event, _mode, _directory, _name) do
        apply(Hob.Native.Backend.module(), :prompt_path, [
          _runtime,
          _window_id,
          _event,
          _mode,
          _directory,
          _name
        ])
      end

      def system_open(_runtime, _kind, _target) do
        apply(Hob.Native.Backend.module(), :system_open, [_runtime, _kind, _target])
      end

      def inspect_layout(_runtime, _window_id) do
        apply(Hob.Native.Backend.module(), :inspect_layout, [_runtime, _window_id])
      end

      def inject_input(_runtime, _window_id, _names, _numbers, _modifiers) do
        apply(Hob.Native.Backend.module(), :inject_input, [
          _runtime,
          _window_id,
          _names,
          _numbers,
          _modifiers
        ])
      end

      def inspect_window(_runtime, _window_id) do
        apply(Hob.Native.Backend.module(), :inspect_window, [_runtime, _window_id])
      end

      def capture_window(_runtime, _window_id, _rect) do
        apply(Hob.Native.Backend.module(), :capture_window, [_runtime, _window_id, _rect])
      end

      def clock(_runtime, _action, _milliseconds, _caret) do
        apply(Hob.Native.Backend.module(), :clock, [_runtime, _action, _milliseconds, _caret])
      end

      def text_scale(_action, _scale) do
        apply(Hob.Native.Backend.module(), :text_scale, [_action, _scale])
      end

      def capture_support() do
        apply(Hob.Native.Backend.module(), :capture_support, [])
      end

      def appearance(_runtime, _mode) do
        apply(Hob.Native.Backend.module(), :appearance, [_runtime, _mode])
      end

      def clipboard(_runtime, _action, _text) do
        apply(Hob.Native.Backend.module(), :clipboard, [_runtime, _action, _text])
      end

      def frame_times(_runtime, _window_id, _since) do
        apply(Hob.Native.Backend.module(), :frame_times, [_runtime, _window_id, _since])
      end

      def test_crash(_kind) do
        apply(Hob.Native.Backend.module(), :test_crash, [_kind])
      end

      def observe_input(_runtime, _action) do
        apply(Hob.Native.Backend.module(), :observe_input, [_runtime, _action])
      end

      def os_accessibility(_runtime, _window_id) do
        apply(Hob.Native.Backend.module(), :os_accessibility, [_runtime, _window_id])
      end

      def window_process_open(_window, _place, _menus) do
        apply(Hob.Native.Backend.module(), :window_process_open, [_window, _place, _menus])
      end

      def window_process_displays() do
        apply(Hob.Native.Backend.module(), :window_process_displays, [])
      end

      def window_process_update(_window_id, _tree, _commands, _menus) do
        apply(Hob.Native.Backend.module(), :window_process_update, [
          _window_id,
          _tree,
          _commands,
          _menus
        ])
      end

      def window_process_drain(_window_id) do
        apply(Hob.Native.Backend.module(), :window_process_drain, [_window_id])
      end

      def window_process_focus(_window_id) do
        apply(Hob.Native.Backend.module(), :window_process_focus, [_window_id])
      end

      def window_process_focus_element(_window_id, _id) do
        apply(Hob.Native.Backend.module(), :window_process_focus_element, [_window_id, _id])
      end

      def window_process_quit_answer(_yes) do
        apply(Hob.Native.Backend.module(), :window_process_quit_answer, [_yes])
      end

      def window_process_ask_for_paths(_window_id, _request) do
        apply(Hob.Native.Backend.module(), :window_process_ask_for_paths, [_window_id, _request])
      end

      def window_process_open_external(_window_id, _request) do
        apply(Hob.Native.Backend.module(), :window_process_open_external, [_window_id, _request])
      end

      def window_process_announce(_window_id, _text, _assertive) do
        apply(Hob.Native.Backend.module(), :window_process_announce, [
          _window_id,
          _text,
          _assertive
        ])
      end

      def window_process_question(_window_id, _texts) do
        apply(Hob.Native.Backend.module(), :window_process_question, [_window_id, _texts])
      end

      def window_process_follow_focus(_process) do
        apply(Hob.Native.Backend.module(), :window_process_follow_focus, [_process])
      end

      def window_process_keep(_window_id) do
        apply(Hob.Native.Backend.module(), :window_process_keep, [_window_id])
      end

      def window_process_ui_scale(_action, _scale) do
        apply(Hob.Native.Backend.module(), :window_process_ui_scale, [_action, _scale])
      end

      def window_process_close(_window_id) do
        apply(Hob.Native.Backend.module(), :window_process_close, [_window_id])
      end

      def window_process_runtime(_window_id) do
        apply(Hob.Native.Backend.module(), :window_process_runtime, [_window_id])
      end

      def window_process_generation(_window_id) do
        apply(Hob.Native.Backend.module(), :window_process_generation, [_window_id])
      end

      def window_process_dropped() do
        apply(Hob.Native.Backend.module(), :window_process_dropped, [])
      end

      def put_resource(_runtime, _resource_id, _resource) do
        apply(Hob.Native.Backend.module(), :put_resource, [_runtime, _resource_id, _resource])
      end

      def drop_resource(_runtime, _resource_id) do
        apply(Hob.Native.Backend.module(), :drop_resource, [_runtime, _resource_id])
      end

      def picture_new(_data, _format, _width, _height, _stride, _max_bytes) do
        apply(Hob.Native.Backend.module(), :picture_new, [
          _data,
          _format,
          _width,
          _height,
          _stride,
          _max_bytes
        ])
      end

      def picture_decode(_bytes, _max_width, _max_height, _max_bytes) do
        apply(Hob.Native.Backend.module(), :picture_decode, [
          _bytes,
          _max_width,
          _max_height,
          _max_bytes
        ])
      end

      def picture_memory() do
        apply(Hob.Native.Backend.module(), :picture_memory, [])
      end

      def stream_open(_runtime, _stream_id) do
        apply(Hob.Native.Backend.module(), :stream_open, [_runtime, _stream_id])
      end

      def stream_open_shared(_name, _owner) do
        apply(Hob.Native.Backend.module(), :stream_open_shared, [_name, _owner])
      end

      def stream_push(_stream, _data, _format, _width, _height, _stride) do
        apply(Hob.Native.Backend.module(), :stream_push, [
          _stream,
          _data,
          _format,
          _width,
          _height,
          _stride
        ])
      end

      def stream_close(_stream) do
        apply(Hob.Native.Backend.module(), :stream_close, [_stream])
      end

      def stream_stats(_stream) do
        apply(Hob.Native.Backend.module(), :stream_stats, [_stream])
      end

      def stream_await(_stream, _seq, _timeout_ms) do
        apply(Hob.Native.Backend.module(), :stream_await, [_stream, _seq, _timeout_ms])
      end

      def drain_events(_runtime) do
        apply(Hob.Native.Backend.module(), :drain_events, [_runtime])
      end

      def inject_event(_runtime, _event) do
        apply(Hob.Native.Backend.module(), :inject_event, [_runtime, _event])
      end

      def native_test_start(_width, _height, _commands, _release_focus) do
        apply(Hob.Native.Backend.module(), :native_test_start, [
          _width,
          _height,
          _commands,
          _release_focus
        ])
      end

      def native_test_render(_session, _tree) do
        apply(Hob.Native.Backend.module(), :native_test_render, [_session, _tree])
      end

      def native_test_resize(_session, _width, _height) do
        apply(Hob.Native.Backend.module(), :native_test_resize, [_session, _width, _height])
      end

      def native_test_theme(_session, _dark, _colors, _overlay_opacity) do
        apply(Hob.Native.Backend.module(), :native_test_theme, [
          _session,
          _dark,
          _colors,
          _overlay_opacity
        ])
      end

      def native_test_bounds(_session, _target) do
        apply(Hob.Native.Backend.module(), :native_test_bounds, [_session, _target])
      end

      def native_test_focus(_session, _target) do
        apply(Hob.Native.Backend.module(), :native_test_focus, [_session, _target])
      end

      def native_test_click(_session, _target) do
        apply(Hob.Native.Backend.module(), :native_test_click, [_session, _target])
      end

      def native_test_hover(_session, _target) do
        apply(Hob.Native.Backend.module(), :native_test_hover, [_session, _target])
      end

      def native_test_drag(_session, _from_x, _from_y, _to_x, _to_y) do
        apply(Hob.Native.Backend.module(), :native_test_drag, [
          _session,
          _from_x,
          _from_y,
          _to_x,
          _to_y
        ])
      end

      def native_test_click_at(_session, _x, _y) do
        apply(Hob.Native.Backend.module(), :native_test_click_at, [_session, _x, _y])
      end

      def native_test_scroll(_session, _target, _delta_x, _delta_y) do
        apply(Hob.Native.Backend.module(), :native_test_scroll, [
          _session,
          _target,
          _delta_x,
          _delta_y
        ])
      end

      def native_test_input(_session, _text) do
        apply(Hob.Native.Backend.module(), :native_test_input, [_session, _text])
      end

      def native_test_key(_session, _key, _repeats) do
        apply(Hob.Native.Backend.module(), :native_test_key, [_session, _key, _repeats])
      end

      def native_test_advance(_session, _milliseconds) do
        apply(Hob.Native.Backend.module(), :native_test_advance, [_session, _milliseconds])
      end

      def native_test_idle(_session) do
        apply(Hob.Native.Backend.module(), :native_test_idle, [_session])
      end

      def native_test_events(_session) do
        apply(Hob.Native.Backend.module(), :native_test_events, [_session])
      end

      def native_test_accessibility(_session) do
        apply(Hob.Native.Backend.module(), :native_test_accessibility, [_session])
      end

      def native_test_stop(_session) do
        apply(Hob.Native.Backend.module(), :native_test_stop, [_session])
      end
    end
  end
end
