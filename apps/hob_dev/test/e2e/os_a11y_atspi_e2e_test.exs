Code.require_file("../../../hob_native/test/support/desktop/things_to_click.exs", __DIR__)

defmodule Hob.DevServer.OSA11yATSPIE2ETest do
  # The controlled-form example's AT-SPI tree on Linux, read over its inspector endpoint
  # (`os_a11y`) and compared with aria_snapshot.
  #
  # Starts its own private session bus (with `GSETTINGS_BACKEND=memory` and isolated XDG
  # directories so host dconf is never touched) and a plain `dbus-daemon` accessibility bus
  # with `at-spi2-registryd`, because `at-spi-bus-launcher`'s dbus-broker mode needs
  # systemd and fails inside `dbus-run-session`.
  use ExUnit.Case, async: false

  alias Hob.DevServer.{Apps, Launcher}
  alias Hob.Inspector.Client
  alias Hob.TestSupport.ThingsToClick

  @moduletag :e2e
  @moduletag :capture_log
  @moduletag timeout: 900_000

  @accessibility_conf "/usr/share/defaults/at-spi2/accessibility.conf"
  @registryd_paths [
    "/usr/libexec/at-spi2-registryd",
    "/usr/lib/at-spi2-core/at-spi2-registryd"
  ]

  @skip_reason (cond do
                  not match?({:unix, :linux}, :os.type()) ->
                    "AT-SPI: Linux only"

                  is_nil(System.find_executable("dbus-daemon")) ->
                    "AT-SPI E2E requires dbus-daemon"

                  is_nil(System.find_executable("dbus-send")) ->
                    "AT-SPI E2E requires dbus-send"

                  not File.exists?(@accessibility_conf) ->
                    "AT-SPI E2E requires #{@accessibility_conf}"

                  is_nil(
                    System.find_executable("at-spi2-registryd") ||
                        Enum.find(@registryd_paths, &File.exists?/1)
                  ) ->
                    "AT-SPI E2E requires at-spi2-registryd"

                  true ->
                    false
                end)

  @moduletag skip: @skip_reason

  @root Path.expand("../../../..", __DIR__)
  @form "mix run --no-halt apps/hob/examples/with_views/controlled_form.exs"
  @things "mix run --no-halt apps/hob_native/test/support/desktop/things_to_click_app.exs"
  @disabled "mix run --no-halt apps/hob_native/test/support/desktop/disabled_controls.exs"
  @hidden_focus "mix run --no-halt apps/hob_native/test/support/desktop/hidden_focus.exs"
  @dialog "mix run --no-halt apps/hob_native/test/support/desktop/dialog_app.exs"
  @zero_byte "mix run --no-halt apps/hob_native/test/support/desktop/zero_byte_app.exs"

  @controls "mix run --no-halt apps/hob_native/test/support/desktop/controls_app.exs"

  # The heading, the field's label and the status line are AT-SPI labels named by their
  # text (#102), and the text box gives its value through the Text interface (#108).

  setup do
    start_supervised!({Phoenix.PubSub, name: Hob.DevServer.PubSub})
    start_supervised!(Launcher)
    :ok
  end

  defp registryd_path do
    System.find_executable("at-spi2-registryd") || Enum.find(@registryd_paths, &File.exists?/1)
  end

  defp start_daemon!(args, env, runtime_dir) do
    dbus_daemon = System.find_executable("dbus-daemon")

    port =
      Port.open({:spawn_executable, dbus_daemon}, [
        :binary,
        :exit_status,
        :stderr_to_stdout,
        {:args, args},
        {:env, Enum.map(env, fn {k, v} -> {to_charlist(k), to_charlist(v)} end)},
        {:line, 4096}
      ])

    {:os_pid, os_pid} = Port.info(port, :os_pid)
    on_exit(fn -> stop_os_pid(os_pid, runtime_dir) end)
    address = read_address!(port, "")
    {port, os_pid, address}
  end

  defp read_address!(port, buffer) do
    receive do
      {^port, {:data, {:eol, line}}} ->
        trimmed = String.trim(line)

        if String.starts_with?(trimmed, "unix:") do
          trimmed
        else
          read_address!(port, buffer <> line <> "\n")
        end

      {^port, {:data, {:noeol, chunk}}} ->
        read_address!(port, buffer <> chunk)

      {^port, {:exit_status, status}} ->
        flunk("dbus-daemon exited with #{status}: #{buffer}")
    after
      5_000 ->
        flunk("timed out waiting for dbus-daemon address: #{buffer}")
    end
  end

  defp stop_os_process(port, os_pid, runtime_dir) do
    if Port.info(port) != nil, do: Port.close(port)
    stop_os_pid(os_pid, runtime_dir)
  end

  defp stop_os_pid(os_pid, runtime_dir) do
    if running_for_run?(os_pid, runtime_dir) do
      System.cmd("kill", ["-TERM", Integer.to_string(os_pid)], stderr_to_stdout: true)
      wait_for_exit(os_pid, runtime_dir, 20)
    end

    :ok
  end

  defp wait_for_exit(os_pid, runtime_dir, 0) do
    if running_for_run?(os_pid, runtime_dir) do
      System.cmd("kill", ["-KILL", Integer.to_string(os_pid)], stderr_to_stdout: true)
    end

    :ok
  end

  defp wait_for_exit(os_pid, runtime_dir, attempts) do
    if running_for_run?(os_pid, runtime_dir) do
      Process.sleep(50)
      wait_for_exit(os_pid, runtime_dir, attempts - 1)
    else
      :ok
    end
  end

  # Guard against ever signalling a reused PID or a user session daemon: only signal
  # live (non-zombie) processes carrying this test's isolated XDG_RUNTIME_DIR.
  defp running_for_run?(os_pid, runtime_dir) do
    marker = "XDG_RUNTIME_DIR=#{runtime_dir}"

    with {:ok, stat} <- File.read("/proc/#{os_pid}/stat"),
         [_, rest] <- String.split(stat, ") ", parts: 2),
         false <- String.starts_with?(rest, ["Z ", "X "]),
         {:ok, environ} <- File.read("/proc/#{os_pid}/environ") do
      marker in String.split(environ, <<0>>, trim: true)
    else
      _ -> false
    end
  end

  defp with_atspi_bus(fun) do
    # Not ExUnit's :tmp_dir: there are sockets in it, and a socket's path may have 107 bytes.
    tmp = Path.join(System.tmp_dir!(), "hob-atspi-e2e-#{System.unique_integer([:positive])}")
    on_exit(fn -> File.rm_rf(tmp) end)

    runtime_dir = Path.join(tmp, "run")
    config_dir = Path.join(tmp, "config")
    File.mkdir_p!(runtime_dir)
    File.mkdir_p!(config_dir)
    File.chmod!(runtime_dir, 0o700)

    # NO_AT_BRIDGE/GTK_A11Y stop xdg-desktop-portal-gtk (activated by ashpd) from calling
    # org.a11y.Bus.GetAddress, which would trigger at-spi-bus-launcher's dbus-broker mode,
    # crash it without systemd, and reset ScreenReaderEnabled back to false.
    base_env = [
      {"XDG_RUNTIME_DIR", runtime_dir},
      {"XDG_CONFIG_HOME", config_dir},
      {"GSETTINGS_BACKEND", "memory"},
      {"NO_AT_BRIDGE", "1"},
      {"GTK_A11Y", "none"}
    ]

    {session_port, session_pid, session_addr} =
      start_daemon!(["--session", "--print-address=1", "--nofork"], base_env, runtime_dir)

    {a11y_port, a11y_pid, a11y_addr} =
      start_daemon!(
        ["--config-file=#{@accessibility_conf}", "--print-address=1", "--nofork"],
        [{"DBUS_SESSION_BUS_ADDRESS", session_addr} | base_env],
        runtime_dir
      )

    reg_port =
      Port.open({:spawn_executable, registryd_path()}, [
        :binary,
        :exit_status,
        :stderr_to_stdout,
        {:env,
         Enum.map(
           [{"AT_SPI_BUS_ADDRESS", a11y_addr}, {"DBUS_SESSION_BUS_ADDRESS", session_addr}] ++
             base_env,
           fn {k, v} -> {to_charlist(k), to_charlist(v)} end
         )}
      ])

    {:os_pid, reg_pid} = Port.info(reg_port, :os_pid)
    on_exit(fn -> stop_os_pid(reg_pid, runtime_dir) end)

    try do
      env = [
        {"DBUS_SESSION_BUS_ADDRESS", session_addr},
        {"AT_SPI_BUS_ADDRESS", a11y_addr} | base_env
      ]

      # Wait for at-spi2-registryd to claim org.a11y.atspi.Registry on the a11y bus.
      wait_for_registry!(a11y_addr, env)

      # Enable ScreenReaderEnabled on the private session bus (never touches host dconf).
      {output, 0} =
        System.cmd(
          "dbus-send",
          [
            "--session",
            "--reply-timeout=5000",
            "--print-reply",
            "--dest=org.a11y.Bus",
            "/org/a11y/bus",
            "org.freedesktop.DBus.Properties.Set",
            "string:org.a11y.Status",
            "string:ScreenReaderEnabled",
            "variant:boolean:true"
          ],
          env: env,
          stderr_to_stdout: true
        )

      assert output =~ "method return"
      # Wait for our port to remain alive and double-check ScreenReaderEnabled before launch.
      {check, 0} =
        System.cmd(
          "dbus-send",
          [
            "--session",
            "--reply-timeout=5000",
            "--print-reply",
            "--dest=org.a11y.Bus",
            "/org/a11y/bus",
            "org.freedesktop.DBus.Properties.Get",
            "string:org.a11y.Status",
            "string:ScreenReaderEnabled"
          ],
          env: env,
          stderr_to_stdout: true
        )

      assert check =~ "boolean true"
      fun.(Map.new(env))
    after
      stop_os_process(reg_port, reg_pid, runtime_dir)
      stop_os_process(a11y_port, a11y_pid, runtime_dir)
      stop_os_process(session_port, session_pid, runtime_dir)
      File.rm_rf(tmp)
    end
  end

  defp wait_for_registry!(a11y_addr, env, attempts \\ 40) do
    # Poll NameHasOwner rather than calling the registry directly, so dbus-daemon does
    # not auto-activate the system .service file (which passes --use-gnome-session).
    {output, status} =
      System.cmd(
        "dbus-send",
        [
          "--bus=#{a11y_addr}",
          "--reply-timeout=1000",
          "--print-reply",
          "--dest=org.freedesktop.DBus",
          "/org/freedesktop/DBus",
          "org.freedesktop.DBus.NameHasOwner",
          "string:org.a11y.atspi.Registry"
        ],
        env: env,
        stderr_to_stdout: true
      )

    cond do
      status == 0 and output =~ "boolean true" ->
        :ok

      attempts > 0 ->
        Process.sleep(50)
        wait_for_registry!(a11y_addr, env, attempts - 1)

      true ->
        flunk("at-spi2-registryd did not claim org.a11y.atspi.Registry: #{output}")
    end
  end

  defp with_app(command, name, env, fun) do
    assert {:ok, %{status: :running}} =
             Launcher.launch(%{
               "command" => command,
               "cwd" => @root,
               "name" => name,
               "headless" => true,
               "env" => env,
               "timeout" => 600_000
             })

    try do
      {:ok, endpoint} = Apps.endpoint(name)
      fun.(endpoint)
    after
      Launcher.stop(name)
    end
  end

  defp request!(endpoint, command, args \\ %{}) do
    assert {:ok, result} = Client.request(endpoint, command, args, 60_000)
    result
  end

  # `test_helpers_test.exs` clicks in the same windows and compares with the inspector: so what a
  # screen reader says can be used is what hears a click. What nobody can see isn't told (#125).
  test "a screen reader hears of the same things as the inspector, and what is disabled" do
    with_atspi_bus(fn env ->
      with_app(@things, "things-atspi", env, fn endpoint ->
        windows =
          for {args, number} <- Enum.with_index(ThingsToClick.all(), 1) do
            request = %{"window" => Integer.to_string(number), "format" => "tree"}
            said = things(request!(endpoint, "os_a11y", request)["nodes"])
            seen = things(request!(endpoint, "aria_snapshot", request)["nodes"])
            %{args: args, said: said, seen: seen}
          end

        # Told always. The inspector has it only while the pointer is over the group.
        {shown_by_group, windows} =
          Enum.split_with(windows, &(&1.args[:class] == "invisible group-hover:visible"))

        assert [%{said: [_button, _checkbox]}] = shown_by_group
        assert for(%{said: said, seen: seen} = row <- windows, said != seen, do: row) == []
        assert Enum.any?(windows, &(&1.said == []))
      end)
    end)
  end

  # A `<div>` with a click and no role isn't told, and a row by another name. "More" is what opens
  # the popover: a button for screen readers, and for the inspector only the text in it.
  defp things(nodes) do
    for {role, name, state} <- usable(nodes),
        role in ~w(button checkbox listbox tree treeitem option listitem),
        name not in [nil, "More"] or role != "button",
        do: {if(role == "option", do: "listitem", else: role), name, state}
  end

  # What can be used, by role and name, and whether it is disabled.
  defp usable(nodes) do
    Enum.flat_map(nodes, fn node ->
      state = if node["enabled"] == false, do: :disabled, else: :enabled
      [{node["role"], node["name"], state} | usable(node["children"] || [])]
    end)
  end

  defp places(nodes) do
    Enum.flat_map(nodes, fn node ->
      inside = places(node["children"] || [])

      case node["native"] do
        %{"posinset" => position, "setsize" => size} ->
          [{node["name"], {position, size}} | inside]

        _native ->
          inside
      end
    end)
  end

  # AccessKit's own adapter says it of some roles only: ours is patched (#124).
  @holds_others ~w(group heading text columnheader cell tablist)

  test "whatever is disabled says so to a screen reader" do
    with_atspi_bus(fn env ->
      with_app(@disabled, "disabled-atspi", env, fn endpoint ->
        said = fn window ->
          request = %{"window" => window, "format" => "tree"}

          for {role, name, state} <- usable(request!(endpoint, "os_a11y", request)["nodes"]),
              role not in @holds_others,
              do: {{role, name}, state}
        end

        enabled = said.("enabled")
        assert length(enabled) >= 24
        assert Enum.reject(enabled, &match?({_control, :enabled}, &1)) == []

        # What is said after an item: "1 of 40". Only what is drawn is in the tree.
        nodes =
          request!(endpoint, "os_a11y", %{"window" => "enabled", "format" => "tree"})["nodes"]

        places = Map.new(places(nodes))
        assert %{"List row" => {"1", "40"}, "Tree row" => {"1", "3"}} = places
        assert {"1", "500"} in Map.values(places)

        # A table's head is a row, and isn't disabled.
        disabled = said.("disabled")
        assert Enum.map(disabled, &elem(&1, 0)) == Enum.map(enabled, &elem(&1, 0))
        assert [{{"row", nil}, :enabled}] = Enum.reject(disabled, &match?({_, :disabled}, &1))

        assert {{"button", "Zero \uFFFD byte"}, :disabled} in disabled

        menu = said.("menu")

        assert {{"menuitem", "One"}, :enabled} in menu and
                 {{"menuitem", "Two"}, :disabled} in menu
      end)
    end)
  end

  # Its node is gone then, and AccessKit panics on a focus that isn't in the tree, which ends the VM.
  test "what has the focus can be hidden, itself or with the box around it" do
    with_atspi_bus(fn env ->
      with_app(@hidden_focus, "hidden-focus-atspi", env, fn endpoint ->
        told = fn -> request!(endpoint, "os_a11y")["snapshot"] end

        focused? = fn target ->
          request!(endpoint, "find", %{"query" => target})
          |> Enum.any?(&(&1["id"] == target and &1["focused"] == true))
        end

        step_is = fn step ->
          shown = %{"target" => %{"text" => "Step #{step}"}, "visible" => true}
          assert %{"pass" => true} = request!(endpoint, "expect", shown)
        end

        for target <- ["field", "button", "list"] do
          request!(endpoint, "focus", %{"target" => target})
          assert focused?.(target)
          assert told.() =~ "Row one"

          for step <- 1..8 do
            request!(endpoint, "press", %{"key" => "primary-j"})
            step_is.(step)
            snapshot = told.()
            shown? = rem(step, 2) == 0
            assert {target, step, snapshot =~ ~s("Field")} == {target, step, shown?}
            assert {target, step, snapshot =~ "Row one"} == {target, step, shown?}
            # It is where it was, for the keys too.
            if shown?, do: assert({target, step, focused?.(target)} == {target, step, true})
          end

          request!(endpoint, "press", %{"key" => "primary-k"})
          step_is.(0)
        end
      end)
    end)
  end

  # Only a plain container and a popover recorded the controls directly in them (#97).
  test "a button is there for an agent and for a screen reader wherever it stands" do
    with_atspi_bus(fn env ->
      with_app(@controls, "controls-atspi", env, fn endpoint ->
        report = request!(endpoint, "os_a11y", %{"format" => "tree"})
        %{"nodes" => shown} = request!(endpoint, "aria_snapshot", %{"format" => "tree"})

        places = ~w(list table tree collection accordion drop fade frost status)

        assert for(place <- places, ("in-" <> place) not in buttons(report["nodes"]), do: place) ==
                 []

        assert for(place <- places, ("in-" <> place) not in buttons(shown), do: place) == []

        for place <- places do
          request!(endpoint, "click", %{"target" => "in-" <> place})
          request!(endpoint, "settle")
          assert request!(endpoint, "aria_snapshot")["snapshot"] =~ "Pressed: in-" <> place
        end

        ids = Enum.map(report["differences"], & &1["element"]["id"])
        assert for(place <- places, ("in-" <> place) in ids, do: place) == []
      end)
    end)
  end

  defp buttons(nodes) do
    Enum.flat_map(nodes, fn node ->
      own = if node["role"] == "button", do: [node["id"]], else: []
      own ++ buttons(node["children"] || [])
    end)
  end

  test "AT-SPI follows the form, its text and the field's value included" do
    with_atspi_bus(fn env ->
      with_app(@form, "form-atspi", env, fn endpoint ->
        report = request!(endpoint, "os_a11y")

        assert %{"platform" => "linux", "api" => "atspi", "window" => "Controlled Form"} = report

        assert report["snapshot"] ==
                 ~s(- text: Profile\n) <>
                   ~s(- text: Display name \(required\)\n) <>
                   ~s(- textbox "Display name" #display-name: Ada Lovelace\n) <>
                   ~s(- button "Desktop notifications" #notifications [checked]\n) <>
                   ~s(- button "Save" #save\n) <>
                   ~s(- text: Saved\n)

        assert report["differences"] == []
        assert report["counts"] == %{}

        request!(endpoint, "fill", %{"target" => "display-name", "text" => "Grace Hopper"})
        request!(endpoint, "uncheck", %{"target" => "notifications"})
        report = request!(endpoint, "os_a11y", %{"format" => "tree"})

        assert [
                 %{"role" => "text", "name" => "Profile", "native" => %{"atspi_role" => "label"}},
                 %{"role" => "text", "name" => "Display name (required)"},
                 %{
                   "id" => "display-name",
                   "name" => "Display name",
                   "value" => "Grace Hopper",
                   "native" => %{"atspi_role" => "entry"}
                 },
                 %{"id" => "notifications", "native" => %{"atspi_role" => "toggle button"}} =
                   switch,
                 %{"id" => "save", "role" => "button", "native" => %{"atspi_role" => "button"}},
                 %{"role" => "text", "name" => "Unsaved"}
               ] = report["nodes"]

        assert switch["checked"] == false
        assert report["counts"] == %{}

        # A headless window is never active: focus isn't compared.
        assert %{"compared" => false, "reason" => "AT-SPI reports" <> _} = report["focus"]
      end)
    end)
  end

  test "AT-SPI has an open dialog with its title, its content and its close button" do
    with_atspi_bus(fn env ->
      env = Map.put(env, "HOB_HEADLESS_E2E_TITLE", "Dialog AT-SPI")

      with_app(@dialog, "dialog-atspi", env, fn endpoint ->
        refute request!(endpoint, "os_a11y")["snapshot"] =~ "- dialog"

        request!(endpoint, "click", %{"target" => "open"})
        request!(endpoint, "expect", %{"target" => "rename-name", "visible" => true})
        report = request!(endpoint, "os_a11y")

        assert report["snapshot"] =~ ~s(- dialog "Rename the note")
        assert report["snapshot"] =~ ~s(- textbox "Name" #rename-name: Draft)
        assert report["snapshot"] =~ ~s(- button "Close" #rename-close)
        assert report["differences"] == []
      end)
    end)
  end

  # D-Bus carries no zero byte. One in any text ended AT-SPI for the app until it was restarted.
  for kind <- ["view", "window"] do
    test "a zero byte in the texts of a #{kind} leaves AT-SPI working" do
      with_atspi_bus(fn env ->
        env =
          Map.merge(env, %{
            "HOB_HEADLESS_E2E_TITLE" => "Zero byte",
            "HOB_ZERO_BYTE_KIND" => unquote(kind)
          })

        with_app(@zero_byte, "zero-byte-#{unquote(kind)}", env, fn endpoint ->
          assert request!(endpoint, "os_a11y")["snapshot"] =~ ~s(- textbox "Field" #field: fine)

          request!(endpoint, "click", %{"target" => "toggle"})
          snapshot = request!(endpoint, "os_a11y")["snapshot"]

          assert snapshot =~ "- text: te\uFFFDxt\n"
          assert snapshot =~ ~s(- group "te\uFFFDxt" #named\n)
          assert snapshot =~ ~s(- textbox "Field" #field: te\uFFFDxt\n)
          # A surface shows a document as it is. Only AT-SPI gets it without the zero byte.
          assert snapshot =~ "- textbox: te xt\n"
          # Nobody typed into the field.
          assert snapshot =~ "- text: Edits: 0\n"

          request!(endpoint, "click", %{"target" => "toggle"})
          assert request!(endpoint, "os_a11y")["snapshot"] =~ "- text: fine"
        end)
      end)
    end
  end
end
