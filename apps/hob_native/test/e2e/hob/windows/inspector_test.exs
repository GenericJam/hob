defmodule Hob.Windows.InspectorE2ETest do
  use Hob.TestSupport.Desktop.WindowCase, async: false

  import ExUnit.CaptureLog

  alias Hob.Inspector
  alias Hob.Inspector.Diagnostics
  alias Hob.Inspector.Flow
  alias Hob.Inspector.PNG
  alias Hob.Inspector.Trace
  alias Hob.Socket
  alias Hob.TestSupport.Desktop.HeadlessProcess
  alias Hob.TestSupport.Desktop.Linux
  alias Hob.Windows

  defmodule Form do
    @moduledoc false
    use Hob.Window

    @impl Hob.Window
    def mount(args, socket) do
      defaults = %{name: "", secret: "", language: "rust", on: false, saved: 0, stay: false}
      {:ok, Socket.assign(socket, Map.merge(defaults, args))}
    end

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div id="form" class={["flex flex-col w-full h-full gap-2 p-2", if(@saved > 0, do: "bg-red-500", else: "bg-white")]}>
        <Hob.UI.input id="name" label="Name" value={@name} on_change={:name} />
        <Hob.UI.input id="secret" label="Password" masked={true} value={@secret} on_change={:secret} />
        <Hob.UI.select
          id="language"
          label="Language"
          value={@language}
          options={[{"Rust", "rust"}, {"Elixir", "elixir"}, {"Zig", "zig"}]}
          on_change={:language}
        />
        <Hob.UI.checkbox id="on" label="On" checked={@on} on_change={:on} />
        <Hob.UI.button id="save" label="Save" disabled={@name == ""} on_click={{:save, 1}} />
        <div id="raise" on_click={:raise}><text>Raise</text></div>
        <text id="saved">Saved {@saved} times</text>
      </div>
      """
    end

    @impl Hob.Window
    def handle_info({:change, field, value}, socket),
      do: {:noreply, Socket.assign(socket, field, value)}

    def handle_info({:click, {:save, n}, %{modifiers: held}}, socket) do
      if :shift in held, do: Process.sleep(700)
      {:noreply, Socket.update(socket, :saved, &(&1 + n))}
    end

    def handle_info({:click, :raise, _info}, _socket), do: raise("SECRET")

    @impl Hob.Window
    def handle_close(%{assigns: %{stay: stay}} = socket),
      do: {if(stay, do: :stay, else: :close), socket}
  end

  defmodule Restless do
    @moduledoc "Has other elements each time it draws, as fast as it can."
    use Hob.Window

    @impl Hob.Window
    def mount(_args, socket) do
      send(self(), :next)
      {:ok, Socket.assign(socket, count: 0, stopped: false)}
    end

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div class="flex flex-col w-full h-full">
        <text :for={n <- 1..rem(@count, 7)//1} id={"extra-#{n}"}>{"extra #{n}"}</text>
        <Hob.UI.button id="stop" label="Stop" on_click={:stop} />
      </div>
      """
    end

    @impl Hob.Window
    def handle_info(:next, socket) do
      unless socket.assigns.stopped, do: send(self(), :next)
      {:noreply, Socket.update(socket, :count, &(&1 + 1))}
    end

    def handle_info({:click, :stop, _info}, socket),
      do: {:noreply, Socket.assign(socket, :stopped, true)}
  end

  defmodule Password do
    @moduledoc "Its field has another tag after each change, and `:pause` holds the window up."
    use Hob.Window

    @impl Hob.Window
    def mount(_args, socket), do: {:ok, Socket.assign(socket, text: "", revision: 0)}

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div class="flex flex-col w-full h-full p-2">
        <Hob.UI.input id="password" label="Password" masked={true} value={@text} on_change={{:typed, @revision}} />
      </div>
      """
    end

    @impl Hob.Window
    def handle_info(:pause, socket) do
      Process.sleep(150)
      {:noreply, Socket.update(socket, :revision, &(&1 + 1))}
    end

    def handle_info({:change, {:typed, _revision}, "raise" <> _rest = text}, _socket),
      do: raise("no user with the password #{text}")

    def handle_info({:change, {:typed, _revision}, text}, socket),
      do: {:noreply, Socket.assign(socket, :text, text)}
  end

  setup %{windows: windows} do
    {:ok, id, _pid} = Windows.open(windows, :form, Form, %{}, title: "Form", size: {400, 360})
    %{id: id}
  end

  test "a window is looked at", %{windows: app, id: id} do
    assert [%{id: ^id, name: :form, title: "Form", size: [400.0, 360.0], minimized: false}] =
             Inspector.windows(app)

    assert %{window_id: ^id, width: 400.0, elements: [_ | _]} = Inspector.layout(app)
    assert [%{x: x, width: width}] = Inspector.find(app, role: "button", name: "Save")
    assert x >= 0 and width > 0

    %{snapshot: snapshot} = Inspector.aria_snapshot(app)
    assert snapshot =~ ~s(textbox "Name" #name)
    assert snapshot =~ ~s(button "Save" #save [disabled])
    assert snapshot =~ ~s(checkbox "On" #on)

    scale = pixels_per_point(app)
    assert %{png: png, width: width, height: height} = Inspector.screenshot(app, nil)
    assert {width, height} == {400 * scale, 360 * scale}
    assert {:ok, _image} = PNG.decode(png)

    assert %{layout: true, input: true, screenshot: true, clock: true, environment: true} =
             Diagnostics.capabilities(app)
  end

  test "a window is driven as a person would", %{windows: app} do
    result = Inspector.fill(app, [role: "textbox", name: "Name"], "Ada")
    assert result.effect.assigns_changed == [:name]
    assert %{type: :change, event: :name, value: "Ada"} = List.last(result.events)

    Inspector.type(app, " L")
    Inspector.press(app, "backspace")
    assert Inspector.assigns(app).name == "Ada "

    assert %{events: [event], effect: effect} = Inspector.click(app, "save")
    assert %{type: :click, event: {:save, 1}} = event
    assert %{verdict: "changed state", assigns_changed: [:saved], redrawn: true} = effect
    Inspector.expect(app, "saved", text: "Saved 1 times")

    assert %{value: "zig"} = Inspector.select_option(app, "language", "Zig")
    Inspector.check(app, "on")
    assert %{language: "zig", on: true} = Inspector.assigns(app)
  end

  test "an action waits for a handler that takes its time", %{windows: app} do
    Inspector.fill(app, "name", "Ada")

    assert %{effect: %{handled: 1, assigns_changed: [:saved]}} =
             Inspector.click(app, "save", modifiers: ["shift"])
  end

  test "a look right after a message sees what was drawn of it", %{windows: app} do
    for n <- 1..20 do
      send(Windows.whereis(app, :form), {:click, {:save, 1}, %{modifiers: []}})
      assert [%{text: text}] = Inspector.find(app, tag: "text", test_id: "saved")
      assert text == "Saved #{n} times"
    end
  end

  test "what is typed into a masked field is shown nowhere", %{windows: app} do
    result = Inspector.fill(app, "secret", "hunter2")
    refute inspect(result) =~ "hunter2"
    refute inspect(Inspector.events(app)) =~ "hunter2"
    refute inspect(Inspector.layout(app)) =~ "hunter2"
    refute inspect(Inspector.aria_snapshot(app)) =~ "hunter2"
    # As with a view, the assigns are the app's own.
    assert Inspector.assigns(app).secret == "hunter2"
  end

  @tag :tmp_dir
  test "nor if the window is slow and the field's tag has changed meanwhile", %{
    windows: app,
    tmp_dir: tmp
  } do
    {:ok, _id, pid} = Windows.open(app, :password, Password, %{}, size: {400, 360})
    {:ok, trace} = Trace.start(app, path: tmp, screenshots: false)
    {:ok, recorder} = Inspector.record_start(app, name: "password")

    log =
      capture_log(fn ->
        for text <- ["hunter2", "raise-hunter2"] do
          for _n <- 1..3, do: send(pid, :pause)
          args = %{"target" => "password", "text" => text, "window" => "password"}
          refute inspect(Trace.run(trace, "fill", args)) =~ "hunter2"
        end
      end)

    # Every edit was handled, and by then its tag was in no tree any more.
    events = for %{event: {:typed, _revision}} = event <- Inspector.events(app), do: event
    assert [_, _ | _] = events
    assert Enum.all?(events, &(&1.value == "[masked]"))
    assert Inspector.assigns(app, window: :password).text =~ "hunter2"
    assert Enum.any?(events, &(to_string(&1[:error]) =~ "RuntimeError"))

    assert log =~ "handle_info/2 failed"
    %{files: files} = Trace.stop(trace)

    written =
      for file <- files, path = Path.join(tmp, file), File.regular?(path), do: File.read!(path)

    for shown <- [log, inspect(events), inspect(Inspector.record_stop(recorder)) | written],
        do: refute(shown =~ "hunter2")
  end

  test "a handler that raised is told with its event", %{windows: app} do
    assert %{events: [%{event: :raise, error: error}]} = Inspector.click(app, "raise")
    assert error =~ "(RuntimeError) SECRET"
  end

  test "each window is driven by its name", %{windows: app, id: id} do
    {:ok, other, _pid} = Windows.open(app, "other", Form, %{name: "Bob"}, size: {400, 360})

    Inspector.click(app, "save", window: "other")
    assert Inspector.assigns(app, window: "other").saved == 1
    assert Inspector.assigns(app, window: :form).saved == 0

    # A terminal can't tell a name that is a number from an ID.
    {:ok, _id, _pid} = Windows.open(app, "4711", Form, %{name: "Eve"}, size: {400, 360})
    Inspector.click(app, "save", window: 4711)
    assert Inspector.assigns(app, window: "4711").saved == 1
    assert %{closed: true} = Inspector.close(app, window: 4711, timeout: 30_000)

    assert Enum.map(Inspector.windows(app), & &1.id) == [id, other]
    assert %{state: "paused"} = Inspector.clock(app, :pause)
    assert %{state: "running"} = Inspector.clock(app, :resume)
    assert %{appearance: :dark} = Inspector.appearance(app, :dark)
    assert %{appearance: _system} = Inspector.appearance(app, :system)

    assert %{windows: [%{window: ^other, frames: frames}]} = Inspector.perf(app, window: "other")
    assert frames > 0
  end

  test "close asks the window, which may refuse", %{windows: app} do
    {:ok, _id, _pid} = Windows.open(app, :stays, Form, %{stay: true})

    assert %{closed: false, events: [%{type: :window_close_request}]} =
             Inspector.close(app, window: :stays, timeout: 300)

    assert %{closed: true} = Inspector.close(app, window: :form, timeout: 30_000)
    assert [%{name: :stays}] = Inspector.windows(app)
  end

  test "settle waits until a window is still", %{windows: app} do
    pid = Windows.whereis(app, :form)
    for _n <- 1..3, do: send(pid, {:click, {:save, 1}, %{modifiers: [:shift]}})
    assert %{quiet: true} = Inspector.settle(app)
    assert Inspector.assigns(app).saved == 3
  end

  @tag x11()
  test "what a person does is recorded as a flow that replays", %{windows: app} do
    window = Linux.window_id!("Form")
    {:ok, recorder} = Inspector.record_start(app, name: "save")

    for id <- ["name", "save"] do
      %{x: x, y: y, width: width, height: height} = hd(Inspector.find(app, test_id: id))
      Linux.click!(window, round(x + width / 2), round(y + height / 2))
      if id == "name", do: Linux.type!(window, "Ada")
      assert %{pass: true} = Inspector.expect(app, "name", value: "Ada")
    end

    assert %{pass: true} = Inspector.expect(app, nil, assigns: [:saved], equals: 1)
    %{steps: steps} = Inspector.record_stop(recorder)
    assert Enum.map(steps, & &1["cmd"]) == ["click", "fill", "click"]

    :ok = Windows.close(app, :form)
    {:ok, _id, _pid} = Windows.open(app, :form, Form, %{}, title: "Form", size: {400, 360})
    {:ok, flow} = Flow.parse(steps, "save")
    assert %{passed: true, executed: 3} = Flow.run(app, flow)
    assert %{name: "Ada", saved: 1} = Inspector.assigns(app)
  end

  defmodule Picker do
    @moduledoc false
    use Hob.Window

    @impl Hob.Window
    def mount(_args, socket), do: {:ok, Socket.assign(socket, got: nil)}

    @impl Hob.Window
    def render(assigns), do: ~HOB|<Hob.UI.button id="pick" label="Pick" on_click={:pick} />|

    @impl Hob.Window
    def handle_info({:click, :pick, _info}, socket),
      do: {:noreply, Socket.open_files(socket, :it)}

    def handle_info({:open_files, :it, answer}, socket),
      do: {:noreply, Socket.assign(socket, got: answer)}
  end

  # The system's dialog would leave `got` at nil.
  test "a queued answer is heard in place of the system's dialog for files", %{windows: app} do
    {:ok, _id, _pid} =
      Windows.open(app, {:picker, 1}, Picker, %{}, title: "Picker", size: {300, 200})

    assert %{queued: [["/tmp/a.txt"]]} = Inspector.file_chooser(app, ["/tmp/a.txt"])
    Inspector.click(app, "pick", window: ["picker", 1])
    assert Inspector.assigns(app, window: {:picker, 1}).got == {:ok, ["/tmp/a.txt"]}
    assert %{queued: []} = Inspector.file_chooser(app)
  end

  defmodule Bar do
    @moduledoc false
    use Hob.Window

    import Hob.Menu, only: [item: 2, submenu: 2]

    @impl Hob.Window
    def render(assigns), do: ~HOB|<text id="chosen">{inspect(@chosen)}</text>|

    @impl Hob.Window
    def menus(_assigns),
      do: [{"File", [submenu("Export", [item("PDF", {:export, <<255>>})])]}, :window]

    @impl Hob.Window
    def handle_info({:click, tag, %{modifiers: []}}, socket),
      do: {:noreply, assign(socket, :chosen, tag)}

    def handle_info(_told, socket), do: {:noreply, socket}
  end

  test "a menu item is chosen by its path, in a menu in a menu and Close too", %{windows: app} do
    {:ok, _id, _pid} = Windows.open(app, :bar, Bar, %{chosen: nil})
    Inspector.menu(app, ["file", "Export", "PDF"], window: :bar)
    assert Inspector.assigns(app, window: :bar).chosen == {:export, <<255>>}
    Inspector.menu(app, ["File", "Close"], window: :bar)
    assert eventually(fn -> Windows.whereis(app, :bar) == nil end)
  end

  test "a window that never stands still is read as it was drawn", %{windows: app} do
    {:ok, id, _pid} = Windows.open(app, :restless, Restless, %{}, size: {400, 360})
    before = Inspector.assigns(app, window: id).count

    for _n <- 1..20 do
      %{elements: elements} = Inspector.layout(app, window: id)
      # Matched to another tree, an element would have its neighbour's ID.
      for %{id: "extra-" <> n, text: text} <- elements, do: assert(text == "extra #{n}")
      assert %{role: "button", name: "Stop"} = Enum.find(elements, &(&1[:id] == "stop"))
    end

    assert %{quiet: true} = Inspector.settle(app, window: :form)
    %{display: %{queue: queue}} = Diagnostics.health(app)
    assert queue < 5_000
    assert Inspector.assigns(app, window: id).count > before
  end

  @tag :tmp_dir
  test "an app in its own process is driven through its endpoint", %{tmp_dir: tmp} do
    app = "apps/hob/examples/two_windows/run.exs"
    wire = HeadlessProcess.start!("unused", tmp, script: app)

    assert [%{"name" => "busy"}, %{"name" => "writing"}] =
             eventually_two(fn -> HeadlessProcess.request!(wire, "windows") end)

    assert %{"snapshot" => snapshot} =
             HeadlessProcess.request!(wire, "aria_snapshot", %{window: "writing"})

    assert snapshot =~ "textbox"

    assert %{"runtime" => %{"alive" => true}, "windows" => 2} =
             HeadlessProcess.request!(wire, "health")
  end

  defp eventually_two(look) do
    assert eventually(fn -> length(look.()) == 2 end)
    look.()
  end
end
