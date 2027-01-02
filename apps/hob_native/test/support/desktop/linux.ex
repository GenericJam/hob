defmodule Hob.TestSupport.Desktop.Linux do
  @moduledoc false

  import ExUnit.Assertions

  @project_root Mix.Project.project_file() |> Path.dirname()
  @driver_manifest Path.join(
                     @project_root,
                     "test/support/desktop/drivers/linux/Cargo.toml"
                   )

  def window_id!(title) do
    case System.cmd(
           "xdotool",
           ["search", "--sync", "--onlyvisible", "--name", "^#{title}$"],
           stderr_to_stdout: true
         ) do
      {output, 0} -> output |> String.split() |> List.first()
      {output, status} -> flunk("window lookup failed (#{status}): #{output}")
    end
  end

  # X11 only: a window that exists but isn't mapped has no visible match. Application
  # activation has no X11 equivalent.
  def window_presence!(_os_pid, title) do
    window =
      cond do
        search?(["--onlyvisible", "--name", "^#{title}$"]) -> :on_screen
        search?(["--name", "^#{title}$"]) -> :off_screen
        true -> :missing
      end

    %{window: window, app_active: nil}
  end

  defp search?(arguments) do
    case System.cmd("xdotool", ["search" | arguments], stderr_to_stdout: true) do
      {output, 0} -> String.trim(output) != ""
      {_output, _status} -> false
    end
  end

  def request_frame!(window_id, x, y),
    do: command!(["mousemove", "--window", window_id, to_string(x), to_string(y)])

  def click!(window_id, x, y) do
    request_frame!(window_id, x, y)
    command!(["click", "1"])
  end

  def scroll!(window_id, x, y, delta_x, delta_y) do
    request_frame!(window_id, x, y)
    wheel!(delta_y, 4, 5)
    wheel!(delta_x, 6, 7)
  end

  def type!(window_id, text),
    do: command!(["type", "--window", window_id, "--delay", "30", text])

  # Taps keys by name (`"a"`, `"space"`, `"ctrl+shift+n"`, `"F5"`) through XTest in the focused window, as a
  # keyboard does: `delay` ms between them, 10 for about a hundred a second.
  def press_fast!(keys, delay), do: driver!("tap-keys", [to_string(delay) | keys])

  @doc """
  Notes from now on what keys the X server gives a window, for `watched_keys/2`. The window still
  gets them.
  """
  def watch_keys!(window_id) do
    port = driver_port!("watch-keys", [window_id])

    receive do
      {^port, {:data, {:eol, "watching"}}} -> port
      {^port, {:exit_status, status}} -> flunk("watch-keys failed (#{status})")
    after
      120_000 -> flunk("watch-keys didn't start")
    end
  end

  @doc """
  The keys the window has got, by name: `count` presses, and those that the server repeated. Fewer
  if the next doesn't come within a minute. Ends the watch.
  """
  def watched_keys(port, count) do
    keys = watched_keys(port, count, [])
    Port.close(port)
    keys
  end

  defp watched_keys(_port, 0, keys), do: Enum.reverse(keys)

  defp watched_keys(port, left, keys) do
    receive do
      {^port, {:data, {:eol, "pressed " <> _key}}} ->
        watched_keys(port, left, keys)

      {^port, {:data, {:eol, "delivered " <> key}}} ->
        watched_keys(port, left - 1, [name(key) | keys])

      {^port, {:data, {:eol, "repeated " <> key}}} ->
        watched_keys(port, left, [name(key) | keys])
    after
      60_000 -> Enum.reverse(keys)
    end
  end

  # What comes after it is the time.
  defp name(key), do: key |> String.split() |> hd()

  def move_window!(window_id, x, y),
    do: command!(["windowmove", "--sync", window_id, to_string(x), to_string(y)])

  def key!(window_id, key), do: command!(["key", "--window", window_id, linux_key(key)])

  # Through XTest to the focused window (a key sent with --window isn't auto-repeated by
  # the X server).
  def hold_key!(window_id, key, ms) do
    focus!(window_id)
    command!(["keydown", linux_key(key)])

    try do
      Process.sleep(ms)
    after
      command!(["keyup", linux_key(key)])
    end
  end

  # Through XTest to the focused window, in one request batch (the driver): the X server
  # queues them together, so the app reads them in one go.
  def keys!(keys) do
    arguments =
      Enum.flat_map(keys, fn {action, key} when action in [:down, :up] ->
        [to_string(action), linux_key(key)]
      end)

    driver!("keys", arguments)
  end

  # The pointer to the screen's far corner, off the windows the tests open: without a
  # focused window the X server gives keys, and focus, to the window under the pointer.
  def park_pointer! do
    [width, height] =
      command!(["getdisplaygeometry"]) |> String.split() |> Enum.map(&String.to_integer/1)

    # With `--sync` it waits for the pointer to move, forever if it is there already.
    command!(["mousemove", to_string(width - 2), to_string(height - 2)])
    command!(["mousemove", "--sync", to_string(width - 1), to_string(height - 1)])
  end

  # Leaves on the root window the EWMH properties of a window manager that died (as one
  # that crashed does); `clear_window_manager!/0` removes them.
  def stale_window_manager!, do: driver!("stale-window-manager", [])
  def clear_window_manager!, do: driver!("clear-window-manager", [])

  def close_window!(window_id), do: driver!("close-window", [window_id])
  def capture!(window_id, path), do: driver!("capture-window", [window_id, path])

  def window_info!(window_id) do
    output = command!(["getwindowgeometry", "--shell", window_id])

    values =
      output
      |> String.split("\n", trim: true)
      |> Map.new(fn line ->
        [key, value] = String.split(line, "=", parts: 2)
        {String.downcase(key), String.to_integer(value)}
      end)

    [display_width, display_height] =
      command!(["getdisplaygeometry"]) |> String.split() |> Enum.map(&String.to_integer/1)

    %{
      id: window_id,
      frame: %{x: values["x"], y: values["y"], width: values["width"], height: values["height"]},
      display: %{frame: %{x: 0, y: 0, width: display_width, height: display_height}}
    }
  end

  # The minimum size the window asks the window manager for (WM_NORMAL_HINTS), in pixels.
  def minimum_size!(window_id) do
    case "minimum-size" |> driver_output!([window_id]) |> String.split() do
      [width, height] -> %{width: String.to_integer(width), height: String.to_integer(height)}
      [] -> nil
    end
  end

  def repeat_click!(window_id, x, y, count) do
    request_frame!(window_id, x, y)
    command!(["click", "--repeat", to_string(count), "1"])
  end

  def drag!(window_id, from_x, from_y, to_x, to_y) do
    request_frame!(window_id, from_x, from_y)
    command!(["mousedown", "1"])
    Process.sleep(20)

    1..10
    |> Enum.each(fn step ->
      previous_step = step - 1

      command!([
        "mousemove_relative",
        "--sync",
        "--",
        to_string(div((to_x - from_x) * step, 10) - div((to_x - from_x) * previous_step, 10)),
        to_string(div((to_y - from_y) * step, 10) - div((to_y - from_y) * previous_step, 10))
      ])

      Process.sleep(10)
    end)

    command!(["mouseup", "1"])
  end

  def focus!(window_id), do: command!(["windowfocus", "--sync", window_id])

  def resize!(window_id, width, height),
    do: command!(["windowsize", window_id, to_string(width), to_string(height)])

  # Files dragged from another program (the driver) and dropped at a point of the window, through
  # the X server. `how` is one of the driver's words, for a source that behaves or for one that
  # doesn't. Returns what the window told that program: `"taken"` or `"refused"`.
  def drag_files!(window_id, x, y, paths, how \\ "at-once") do
    path = uri_list!(Enum.map(paths, &file_uri/1))

    try do
      "drag-files"
      |> driver_output!([window_id, to_string(x), to_string(y), path, how])
      |> String.trim()
    after
      File.rm(path)
    end
  end

  # Files copied in another program (the driver), which owns the clipboard until the test ends or
  # something else is copied. `how` is one of the driver's words.
  def copy_files!(uris, how) do
    path = uri_list!(uris)
    ExUnit.Callbacks.on_exit(fn -> File.rm(path) end)
    port = driver_port!("own-clipboard", [path, how])
    assert_receive {^port, {:data, {:eol, "ready"}}}, 120_000
    port
  end

  def file_uri(path) do
    "file://" <> URI.encode(path, &(&1 == ?/ or URI.char_unreserved?(&1)))
  end

  defp uri_list!(uris) do
    path = Path.join(System.tmp_dir!(), "hob-files-#{System.unique_integer([:positive])}")
    File.write!(path, Enum.map(uris, &[&1, "\r\n"]))
    path
  end

  def capabilities do
    MapSet.new([
      :window_system,
      :synthetic_input,
      :scroll_wheel,
      :window_capture,
      :native_close
    ])
  end

  defp linux_key(key), do: String.replace(key, "primary+", "ctrl+")

  defp wheel!(delta, positive_delta_button, negative_delta_button) when is_number(delta) do
    count = delta |> abs() |> Kernel./(40) |> Float.ceil() |> trunc()

    if count > 0 do
      button = if delta > 0, do: positive_delta_button, else: negative_delta_button
      command!(["click", "--repeat", to_string(count), to_string(button)])
    end
  end

  defp command!(arguments) do
    case System.cmd("xdotool", arguments, stderr_to_stdout: true) do
      {output, 0} ->
        String.trim(output)

      {output, status} ->
        flunk("xdotool #{Enum.join(arguments, " ")} failed (#{status}): #{output}")
    end
  end

  defp driver!(command, arguments) do
    args = ["run", "--quiet", "--manifest-path", @driver_manifest, "--", command | arguments]

    case System.cmd("cargo", args, stderr_to_stdout: true) do
      {_output, 0} -> :ok
      {output, status} -> flunk("#{command} failed (#{status}): #{output}")
    end
  end

  # What the driver prints; its errors (and cargo's) go to the test's output.
  defp driver_output!(command, arguments) do
    args = ["run", "--quiet", "--manifest-path", @driver_manifest, "--", command | arguments]

    case System.cmd("cargo", args) do
      {output, 0} -> output
      {output, status} -> flunk("#{command} failed (#{status}): #{output}")
    end
  end

  @doc "The driver's Cargo.toml, for a test that runs it from another VM."
  def driver_manifest, do: @driver_manifest

  # A running driver command (`window-manager`) whose output lines come to the caller as
  # port messages; a line on its input stops it.
  def driver_port!(command, arguments \\ [], env \\ []) do
    Port.open({:spawn_executable, System.find_executable("cargo")}, [
      :binary,
      :exit_status,
      line: 1_024,
      env: env,
      args: ["run", "--quiet", "--manifest-path", @driver_manifest, "--", command | arguments]
    ])
  end
end

defmodule Hob.TestSupport.Desktop.Linux.WindowManager do
  @moduledoc false

  # A window manager without EWMH (as twm), the Linux driver's `window-manager`, while the
  # test runs: it maps the windows and reports each `_NET_ACTIVE_WINDOW` request to
  # `owner` as `{:window_manager, :activate, window}`, the X window id as
  # `Hob.TestSupport.Desktop.window!/2` gives it.
  use GenServer

  def start_link(opts), do: GenServer.start_link(__MODULE__, Keyword.fetch!(opts, :owner))

  @impl GenServer
  def init(owner) do
    Process.flag(:trap_exit, true)
    port = Hob.TestSupport.Desktop.Linux.driver_port!("window-manager")

    receive do
      {^port, {:data, {:eol, "ready"}}} -> {:ok, %{port: port, owner: owner}}
      {^port, {:exit_status, status}} -> {:stop, {:window_manager_failed, status}}
    after
      120_000 -> {:stop, :window_manager_not_ready}
    end
  end

  @impl GenServer
  def handle_info({port, {:data, {:eol, "activate " <> window}}}, %{port: port} = state) do
    send(state.owner, {:window_manager, :activate, window})
    {:noreply, state}
  end

  def handle_info({port, {:exit_status, status}}, %{port: port} = state),
    do: {:stop, {:window_manager_exited, status}, state}

  def handle_info(_message, state), do: {:noreply, state}

  # Waits until it is gone, so no later window is redirected to it.
  @impl GenServer
  def terminate(_reason, %{port: port}) do
    if Port.info(port) do
      Port.command(port, "stop\n")

      receive do
        {^port, {:exit_status, _status}} -> :ok
      after
        10_000 -> :ok
      end
    end
  end

  def terminate(_reason, _state), do: :ok
end
