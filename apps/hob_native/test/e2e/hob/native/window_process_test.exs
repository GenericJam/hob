defmodule Hob.Native.WindowProcessE2ETest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias Hob.Event.Tag
  alias Hob.Native.Backend
  alias Hob.Native.GPUI
  alias Hob.TestSupport.Desktop.Linux
  alias Hob.Windows

  @moduletag :e2e
  @moduletag :capture_log
  @moduletag timeout: 180_000

  @x11 [skip: not match?({:unix, :linux}, :os.type()) && "types through X11's XTest"]

  defmodule Field do
    @moduledoc """
    A controlled text field that takes `:slow` ms over every edit and tells `:test` of it. The text
    is kept in the agent `:store`, as an app keeps what must survive a crash.
    """
    use Hob.Window

    alias Hob.Socket

    @tag_of_field {:typed, <<255, 0>>}

    @impl Hob.Window
    def mount(args, _session, socket) do
      {:ok, Socket.assign(socket, Map.put(args, :text, Agent.get(args.store, & &1)))}
    end

    @impl Hob.Window
    def render(assigns) do
      assigns = Map.put(assigns, :tag, @tag_of_field)

      ~HOB"""
      <div class="flex flex-col w-full h-full p-4 gap-3 bg-white text-black">
        <Hob.UI.input
          :if={assigns.field == :component}
          id="field"
          label="Text"
          focus_request={1}
          value={assigns.text}
          on_change={assigns.tag}
        />
        <text_input
          :if={assigns.field == :primitive}
          id="field"
          focus_request={1}
          value={assigns.text}
          on_change={assigns.tag}
        />
        <Hob.UI.virtual_list :if={assigns.field == :row} id="rows" label="Rows" item_height={40} class="h-[80px]">
          <Hob.UI.virtual_list_item id="row">
            <text_input id="field" focus_request={1} value={assigns.text} on_change={assigns.tag} />
          </Hob.UI.virtual_list_item>
        </Hob.UI.virtual_list>
        <text>{String.length(assigns.text)}</text>
      </div>
      """
    end

    @impl Hob.Window
    def handle_info({:change, @tag_of_field, text}, socket) do
      Process.sleep(socket.assigns.slow)
      text = if socket.assigns[:refuse], do: String.replace(text, ~r/\d/, ""), else: text
      Agent.update(socket.assigns.store, fn _before -> text end)
      send(socket.assigns.test, {:text, text})
      {:noreply, Socket.assign(socket, :text, text)}
    end
  end

  defmodule Busy do
    @moduledoc "Has an event, and sends a tree of 200 numbers for it, again and again."
    use Hob.Window

    alias Hob.Socket

    @impl Hob.Window
    def mount(_args, _session, socket) do
      send(self(), :tick)
      {:ok, Socket.assign(socket, :ticks, 0)}
    end

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div class="flex flex-wrap gap-1 bg-white text-black">
        <text :for={n <- 1..200}>{n + assigns.ticks}</text>
      </div>
      """
    end

    @impl Hob.Window
    def handle_info(:tick, socket) do
      send(self(), :tick)
      {:noreply, Socket.update(socket, :ticks, &(&1 + 1))}
    end
  end

  defmodule Told do
    @moduledoc "Sends every message it gets to `:test`, and stays open while `:stay` is true."
    use Hob.Window

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div id="all" class="flex w-full h-full bg-white" on_click={assigns.tag}>
        <text>Click</text>
      </div>
      """
    end

    @impl Hob.Window
    def handle_info(message, socket) do
      send(socket.assigns.test, {:told, self(), message})
      {:noreply, socket}
    end

    @impl Hob.Window
    def handle_close(socket) do
      send(socket.assigns.test, {:asked_to_close, self()})
      {if(socket.assigns.stay, do: :stay, else: :close), socket}
    end
  end

  defmodule Stuck do
    @moduledoc "Stays in `mount/3` for ever if the agent `:gate` says `:shut`."
    use Hob.Window

    @impl Hob.Window
    def mount(args, _session, socket) do
      if Agent.get(args.gate, & &1) == :shut do
        send(args.test, {:mounting, self()})
        Process.sleep(:infinity)
      end

      {:ok, socket}
    end

    @impl Hob.Window
    def render(_assigns), do: ~HOB"<div><text>Ready</text></div>"
  end

  setup do
    %{windows: start_supervised!({Windows, native: GPUI})}
  end

  describe "fast typing in a controlled field" do
    for field <- [:component, :primitive, :row] do
      @tag @x11
      test "ends as it was typed, beside a busy window: #{field}", %{windows: windows} do
        store = start_supervised!({Agent, fn -> "" end})
        id = open_field(windows, %{field: unquote(field), slow: 5, store: store})
        busy = open_busy(windows)
        focus_field(windows)

        typed = 1_000 |> numbered() |> with_corrections() |> type(10) |> texts()

        for text <- typed do
          assert_receive {:text, heard}, 60_000
          assert heard == text
        end

        refute_received {:text, _more}
        assert shown(windows, id) == List.last(typed)
        assert %{ticks: ticks} = assigns(windows, :busy)
        assert ticks > 100
        assert Process.alive?(busy)
      end
    end

    @tag @x11
    test "ends as it was typed when every edit takes 200 ms", %{windows: windows} do
      store = start_supervised!({Agent, fn -> "" end})
      id = open_field(windows, %{field: :component, slow: 200, store: store})
      open_busy(windows)
      focus_field(windows)

      text = 60 |> numbered() |> keys() |> type(20) |> texts() |> List.last()
      # The field is ahead of the app by now, once the last letter is drawn.
      assert eventually(fn -> shown_now(id) == text end)
      refute_received {:text, ^text}

      assert_receive {:text, ^text}, 30_000
      assert shown(windows, id) == text
    end

    for field <- [:component, :primitive] do
      @tag @x11
      test "shows what the app made of it when it refuses some: #{field}", %{windows: windows} do
        store = start_supervised!({Agent, fn -> "" end})

        id =
          open_field(windows, %{field: unquote(field), slow: 20, store: store, refuse: true})

        focus_field(windows)
        typed = "a1b2c3d4e5f6g7h8i9" |> keys() |> type(20) |> texts() |> List.last()
        letters = String.replace(typed, ~r/\d/, "")
        # The last letter comes in the last edit but one.
        assert_receive {:text, ^letters}, 10_000

        assert shown(windows, id) == letters
        assert assigns(windows, :field).text == letters
      end
    end

    # What was typed and not handled goes with the process, and so does what is typed until the
    # next one has something on the screen. That is one piece, and all that may be missing.
    for field <- [:component, :primitive] do
      @tag @x11
      test "goes on in the same window when its process is killed: #{field}", %{windows: windows} do
        store = start_supervised!({Agent, fn -> "" end})
        id = open_field(windows, %{field: unquote(field), slow: 30, store: store})
        focus_field(windows)
        pid = Windows.whereis(windows, :field)
        window = Linux.window_id!("field")
        Linux.move_window!(window, 70, 40)
        Linux.resize!(window, 520, 260)
        place = Linux.window_info!(window).frame

        typing = Task.async(fn -> 400 |> numbered() |> keys() |> type(20) end)
        assert_receive {:text, <<_::binary-size(100), _rest::binary>>}, 20_000
        Process.exit(pid, :kill)
        text = typing |> Task.await(120_000) |> texts() |> List.last()
        got = wait_for_text(String.slice(text, -40, 40))
        assert Windows.whereis(windows, :field) != pid
        assert Linux.window_id!("field") == window
        assert Linux.window_info!(window).frame == place
        assert shown(windows, id) == got
        assert assigns(windows, :field).text == got

        kept = String.length(common_start(text, got))
        assert String.ends_with?(text, String.slice(got, kept..-1//1))
      end
    end
  end

  describe "a window whose process dies" do
    @tag @x11
    test "again and again keeps its place until it is given up on", %{windows: windows} do
      {:ok, _id, _pid} = open(windows, :loop, Told, %{tag: :a, stay: false})
      window = Linux.window_id!("loop")

      for _restart <- 1..5 do
        pid = Windows.whereis(windows, :loop)
        Process.exit(pid, :kill)
        # The new process hears that its window has the focus once it has the window.
        assert_receive {:told, new, {:window, :focus}} when new != pid, 5_000
        assert Linux.window_id!("loop") == window
        flush_told()
      end

      Process.exit(Windows.whereis(windows, :loop), :kill)
      assert eventually(fn -> gone?("loop") end)
      assert Windows.whereis(windows, :loop) == nil
    end

    @tag @x11
    test "can be closed while the next one is stuck", %{windows: windows} do
      gate = start_supervised!({Agent, fn -> :open end})
      {:ok, _id, pid} = open(windows, :stuck, Stuck, %{gate: gate})
      window = Linux.window_id!("stuck")
      Agent.update(gate, fn _open -> :shut end)
      Process.exit(pid, :kill)
      assert_receive {:mounting, stuck}, 5_000
      monitor = Process.monitor(stuck)
      assert Linux.window_id!("stuck") == window

      Linux.close_window!(window)
      assert_receive {:DOWN, ^monitor, :process, ^stuck, :killed}, 5_000
      assert eventually(fn -> gone?("stuck") end)
      Agent.update(gate, fn _shut -> :open end)
      assert {:ok, _id, _pid} = open(windows, :stuck, Stuck, %{gate: gate})
    end
  end

  describe "the user" do
    test "clicks, and the tag comes back as it was", %{windows: windows} do
      for tag <- [:save, {:open, <<255, 0, "caf", 233>>}, "text", %{row: [1.5, nil]}, self()] do
        {:ok, id, pid} = open(windows, :told, Told, %{tag: tag, stay: false})
        :ok = click_at(id, 20.0, 20.0, [])
        assert_receive {:told, ^pid, {:click, ^tag, %{modifiers: []}}}, 5_000

        :ok = click_at(id, 20.0, 20.0, ["shift", "primary"])
        assert_receive {:told, ^pid, {:click, ^tag, %{modifiers: [:primary, :shift]}}}, 5_000
        :ok = Windows.close(windows, :told)
      end
    end

    @tag @x11
    test "asks to close, and the window decides", %{windows: windows} do
      {:ok, _id, staying} = open(windows, :stays, Told, %{tag: :a, stay: true})
      Linux.close_window!(Linux.window_id!("stays"))
      assert_receive {:asked_to_close, ^staying}, 5_000
      assert Windows.whereis(windows, :stays) == staying
      assert %{window: :on_screen} = Linux.window_presence!(nil, "stays")

      {:ok, _id, going} = open(windows, :goes, Told, %{tag: :a, stay: false})
      monitor = Process.monitor(going)
      Linux.close_window!(Linux.window_id!("goes"))
      assert_receive {:DOWN, ^monitor, :process, ^going, :normal}, 5_000
      assert eventually(fn -> gone?("goes") end)
      assert Windows.whereis(windows, :goes) == nil
    end

    @tag @x11
    test "moves the focus, and each window hears of it", %{windows: windows} do
      {:ok, _id, a} = open(windows, :a, Told, %{tag: :a, stay: false})
      assert_receive {:told, ^a, {:window, :focus}}, 5_000
      {:ok, _id, b} = open(windows, :b, Told, %{tag: :b, stay: false})
      assert_receive {:told, ^b, {:window, :focus}}, 5_000

      Linux.focus!(Linux.window_id!("a"))
      assert_receive {:told, ^a, {:window, :focus}}, 5_000
      assert focused(windows) == [:a]

      :ok = Windows.focus(windows, :b)
      assert_receive {:told, ^b, {:window, :focus}}, 5_000
      assert focused(windows) == [:b]
      refute_received {:told, _pid, _message}
    end
  end

  # The test's own process is the window's here, as the contract has it.
  describe "the contract" do
    setup do
      id = System.unique_integer([:positive])
      on_exit(fn -> GPUI.close(id) end)
      %{id: id}
    end

    test "one notice for a queue that fills, and the next only after a drain", %{id: id} do
      :ok = GPUI.open(id, options("notices"), frame(1), self())
      {:ok, runtime} = GPUI.runtime(id)
      queue(runtime, id, 1..3)

      assert_receive {:hob_events, ^id}
      refute_received {:hob_events, ^id}
      info = %{modifiers: []}
      assert GPUI.drain(id) == {:ok, for(n <- 1..3, do: {:click, n, info})}
      assert GPUI.drain(id) == {:ok, []}

      queue(runtime, id, 4..4)
      assert_receive {:hob_events, ^id}
      assert GPUI.drain(id) == {:ok, [{:click, 4, info}]}
    end

    test "an ID is one window at a time, and its events are its own", %{id: id} do
      :ok = GPUI.open(id, options("once"), frame(1), self())
      assert GPUI.open(id, options("twice"), frame(1), self()) == {:error, :already_open}
      {:ok, runtime} = GPUI.runtime(id)
      queue(runtime, id, 1..3)
      before = GPUI.dropped_events()

      assert GPUI.close(id) == :ok
      assert GPUI.close(id) == {:error, :unknown_window}
      assert GPUI.update(id, frame(2)) == {:error, :unknown_window}
      assert GPUI.drain(id) == {:error, :unknown_window}
      assert GPUI.focus(id) == {:error, :unknown_window}

      # What the old window still had is counted, and so is what comes for it now.
      assert GPUI.dropped_events() == before + 3
      assert {:error, _closed} = Backend.inject_event(runtime, click(id, 4))
      assert GPUI.dropped_events() == before + 4

      assert GPUI.open(id, options("again"), frame(1), self()) == :ok
      assert GPUI.drain(id) == {:ok, []}
    end

    test "nobody else may update or drain a window, but anyone may close it", %{id: id} do
      :ok = GPUI.open(id, options("mine"), frame(1), self())

      others =
        Task.await(
          Task.async(fn -> {GPUI.update(id, frame(2)), GPUI.drain(id), GPUI.focus(id)} end)
        )

      assert others == {{:error, :unknown_window}, {:error, :unknown_window}, :ok}
      assert Task.await(Task.async(fn -> GPUI.close(id) end)) == :ok
      assert GPUI.update(id, frame(2)) == {:error, :unknown_window}
    end

    test "a tree that can't be read is refused, and the window lives on", %{id: id} do
      assert GPUI.open(id, options("bad"), %{tree: {:editor, "a"}, menus: []}, self()) ==
               {:error, :invalid_tree}

      :ok = GPUI.open(id, options("good"), frame(1), self())
      assert GPUI.update(id, %{tree: {:editor, "a"}, menus: []}) == {:error, :invalid_tree}
      assert GPUI.update(id, frame(2)) == :ok
    end

    test "only the window of a dead process can be kept, and the next one gets it", %{id: id} do
      assert GPUI.keep(id) == {:error, :unknown_window}
      {pid, monitor} = spawn_monitor(fn -> window_for(id, 1) end)
      {:ok, runtime} = await_window(id)
      assert GPUI.keep(id) == {:error, :process_is_alive}

      queue(runtime, id, 1..3)
      before = GPUI.dropped_events()
      Process.exit(pid, :kill)
      assert_receive {:DOWN, ^monitor, :process, ^pid, :killed}
      # Not kept, it is still the dead process's.
      assert GPUI.open(id, options("kept"), frame(2), self()) == {:error, :already_open}

      assert GPUI.keep(id) == :ok
      assert GPUI.dropped_events() == before + 3
      assert {:error, _dropped} = Backend.inject_event(runtime, click(id, 4))
      assert GPUI.dropped_events() == before + 4
      assert GPUI.update(id, frame(2)) == {:error, :unknown_window}

      {:ok, _ok} = Backend.inject_event(runtime, %{type: :window_close_request, window_id: id})
      assert_receive {:hob_close_request, ^id}

      assert GPUI.open(id, options("kept"), frame(2), self()) == :ok
      assert GPUI.runtime(id) == {:ok, runtime}
      {:ok, _window_id} = Backend.await_frame(runtime, id, 5_000)
      queue(runtime, id, 5..5)
      assert_receive {:hob_events, ^id}
      assert GPUI.drain(id) == {:ok, [{:click, 5, %{modifiers: []}}]}
    end

    test "a request to close that waited as the process died is passed on", %{id: id} do
      {pid, monitor} = spawn_monitor(fn -> window_for(id, 1) end)
      {:ok, runtime} = await_window(id)
      {:ok, _ok} = Backend.inject_event(runtime, %{type: :window_close_request, window_id: id})
      Process.exit(pid, :kill)
      assert_receive {:DOWN, ^monitor, :process, ^pid, :killed}
      assert GPUI.keep(id) == :ok
      assert_receive {:hob_close_request, ^id}
    end

    @tag @x11
    test "a new Hob.Windows closes what an earlier one left without a process", %{id: id} do
      {pid, monitor} = spawn_monitor(fn -> window_for(id, 1) end)
      {:ok, _runtime} = await_window(id)
      Process.exit(pid, :kill)
      assert_receive {:DOWN, ^monitor, :process, ^pid, :killed}
      :ok = GPUI.keep(id)
      assert %{window: :on_screen} = Linux.window_presence!(nil, "left")
      # The one of this test still runs.
      assert GPUI.follow_focus(self()) == {:error, :already_followed}
      assert %{window: :on_screen} = Linux.window_presence!(nil, "left")
      :ok = stop_supervised(Windows)
      :ok = GPUI.follow_focus(self())
      assert eventually(fn -> gone?("left") end)
      assert GPUI.keep(id) == {:error, :unknown_window}
    end

    # What `Hob.Windows` does about a process that dies in open/4: close, and open the same ID
    # again, while the first call may still be running.
    @tag @x11
    test "a process killed while it opens a window leaves nothing behind", %{id: id} do
      for delay <- Enum.concat(0..20, 25..100//25), after_death <- [:close, :keep] do
        {pid, monitor} = spawn_monitor(fn -> window_for(id, 1) end)
        Process.sleep(delay)
        Process.exit(pid, :kill)
        assert_receive {:DOWN, ^monitor, :process, ^pid, :killed}
        assert apply(GPUI, after_death, [id]) in [:ok, {:error, :unknown_window}]

        assert GPUI.open(id, options("after"), frame(2), self()) == :ok
        assert GPUI.update(id, frame(3)) == :ok
        {:ok, runtime} = GPUI.runtime(id)
        assert {:ok, _window_id} = Backend.await_frame(runtime, id, 5_000)
        assert GPUI.close(id) == :ok
      end

      assert eventually(fn -> gone?("left") and gone?("after") end)
    end

    # The tree takes longer to read than the next process needs to get the window.
    test "a process killed in an update never puts its tree over the next one's", %{id: id} do
      large = %{frame(1) | tree: %{frame(1).tree | children: List.duplicate(text("old"), 20_000)}}
      :ok = GPUI.open(id, options("updated"), frame(0), self())
      {:ok, runtime} = GPUI.runtime(id)
      {:ok, _layout} = Backend.inspect_layout(runtime, id)
      :ok = GPUI.close(id)

      for delay <- 0..60//4 do
        {pid, monitor} =
          spawn_monitor(fn ->
            :ok = GPUI.open(id, options("updated"), frame(0), self())
            for _ <- Stream.cycle([1]), do: GPUI.update(id, large)
          end)

        {:ok, runtime} = await_window(id)
        {:ok, _layout} = Backend.inspect_layout(runtime, id)
        Process.sleep(delay)
        Process.exit(pid, :kill)
        assert_receive {:DOWN, ^monitor, :process, ^pid, :killed}
        assert GPUI.keep(id) == :ok
        assert GPUI.open(id, options("updated"), frame(delay), self()) == :ok
        # Long enough for the old call to end.
        Process.sleep(150)
        {:ok, _window_id} = Backend.await_frame(runtime, id, 5_000)
        {:ok, layout} = Backend.inspect_layout(runtime, id)
        assert "#{delay}" in Enum.map(layout.elements, & &1.text)
        assert GPUI.close(id) == :ok
      end
    end
  end

  test "menus say once that they can't be shown yet, whenever they come", %{windows: windows} do
    defmodule WithMenus do
      use Hob.Window

      @impl Hob.Window
      def render(assigns), do: ~HOB"<div><text>{length(assigns.items)}</text></div>"

      @impl Hob.Window
      def menus(%{items: []}), do: []

      def menus(assigns),
        do: [{"File", for(item <- assigns.items, do: Hob.Menu.item(item, item))}]

      @impl Hob.Window
      def handle_info({:item, item}, socket),
        do: {:noreply, Hob.Socket.update(socket, :items, &[item | &1])}
    end

    said = fn log -> length(String.split(log, "has menus, which can't be shown yet")) - 1 end
    {{:ok, _id, pid}, log} = with_log(fn -> open(windows, :menus, WithMenus, %{items: []}) end)
    assert said.(log) == 0

    log =
      capture_log(fn ->
        for item <- ["Save", "Open", "Print"] do
          send(pid, {:item, item})
          %{} = assigns(windows, :menus)
        end
      end)

    assert said.(log) == 1
  end

  test "the inspector is said to see none of these windows" do
    :ok = stop_supervised(Windows)
    before = Application.get_env(:hob, :inspect, false)
    on_exit(fn -> Application.put_env(:hob, :inspect, before) end)
    Application.put_env(:hob, :inspect, true)

    assert capture_log(fn -> start_supervised!({Windows, native: GPUI}) end) =~
             "the inspector can't see the windows of Hob.Windows yet"
  end

  @tag @x11
  test "the menus of Hob.Runtime stay out of these windows", %{windows: windows} do
    args = %{tag: :all, stay: false}
    {:ok, before, _pid} = open(windows, :before, Told, args)
    Linux.move_window!(Linux.window_id!("before"), 500, 0)
    top = top(before, "before")

    {:ok, runtime} = Backend.start_runtime()
    {:ok, lines} = Hob.Display.Native.menu_lines([{"File", [{"Save", "save", nil}]}])

    on_exit(fn ->
      Backend.set_menus(runtime, [])
      Backend.stop_runtime(runtime)
    end)

    # They are drawn above the contents of a window, at once and in every later one.
    {:ok, _} = Backend.set_menus(runtime, lines)
    {:ok, later, _pid} = open(windows, :later, Told, args)
    assert top(later, "later") == top
    refute eventually(fn -> top(before, "before") != top end, 20)
  end

  # ── Windows ───────────────────────────────────────────────────────────────

  defp open(windows, name, module, args) do
    args = Map.put(args, :test, self())
    Windows.open(windows, name, module, args, title: "#{name}", size: {400, 300})
  end

  defp open_field(windows, args) do
    {:ok, id, _pid} = open(windows, :field, Field, args)
    Linux.move_window!(Linux.window_id!("field"), 0, 0)
    {:ok, runtime} = GPUI.runtime(id)
    # From now on every frame says what its fields show.
    {:ok, _layout} = Backend.inspect_layout(runtime, id)
    id
  end

  # Beside the field, not over it: a window that is covered draws nothing.
  defp open_busy(windows) do
    {:ok, _id, pid} = open(windows, :busy, Busy, %{})
    Linux.move_window!(Linux.window_id!("busy"), 500, 0)
    # A new window gets the focus. Before it has, the field still seems to have it.
    assert eventually(fn -> focused(windows) == [:busy] end)
    pid
  end

  defp assigns(windows, name),
    do: Enum.find(Windows.list(windows, timeout: 30_000), &(&1.name == name)).assigns

  defp focused(windows), do: for(%{focused: true, name: name} <- Windows.list(windows), do: name)

  # The first key must not be faster than the focus.
  defp focus_field(windows) do
    :ok = Windows.focus(windows, :field)
    assert eventually(fn -> focused(windows) == [:field] end)
    %{id: id} = Enum.find(Windows.list(windows), &(&1.name == :field))
    window = Linux.window_id!("field")

    # In the window too, or the first keys go nowhere. Only a frame drawn since can tell.
    assert Enum.any?(301..340, fn height ->
             Linux.resize!(window, 400, height)
             Process.sleep(50)
             match?(%{focused: true}, field_element(id))
           end)
  end

  # What the field shows once the app's answer to the last edit is drawn. The window's process
  # has sent that when it answers `assigns/2`.
  defp shown(windows, id) do
    %{} = assigns(windows, :field)
    {:ok, runtime} = GPUI.runtime(id)
    {:ok, _window_id} = Backend.await_frame(runtime, id, 5_000)
    shown_now(id)
  end

  defp shown_now(id), do: field_element(id).value

  defp field_element(id) do
    {:ok, runtime} = GPUI.runtime(id)
    {:ok, layout} = Backend.inspect_layout(runtime, id)
    Enum.find(layout.elements, &(&1.id == "field"))
  end

  # How far down the contents of a `Told` begin.
  defp top(id, title) do
    {:ok, runtime} = GPUI.runtime(id)
    # The first question only makes the frames after it say where things are.
    contents = fn ->
      {:ok, layout} = Backend.inspect_layout(runtime, id)
      Enum.find(layout.elements, &(&1.id == "all"))
    end

    contents.()
    # A window that nothing happens to draws no frame.
    Linux.resize!(Linux.window_id!(title), 410, 300)
    assert eventually(fn -> contents.() != nil end)
    contents.().y
  end

  defp gone?(title), do: Linux.window_presence!(nil, title).window == :missing

  defp options(title),
    do: %{title: title, size: {200, 100}, min_size: nil, resizable: true, chrome: :system}

  defp frame(number),
    do: %{tree: %{type: :div, attrs: %{}, children: [text("#{number}")]}, menus: []}

  defp text(text), do: %{type: :text, attrs: %{}, children: [text]}

  # Run in a process of its own, which has the window until it is killed.
  defp window_for(id, number) do
    :ok = GPUI.open(id, options("left"), frame(number), self())
    Process.sleep(:infinity)
  end

  defp await_window(id) do
    assert eventually(fn -> match?({:ok, _runtime}, GPUI.runtime(id)) end)
    {:ok, runtime} = GPUI.runtime(id)
    # `GPUI.open/4` hasn't returned yet, but the window is there once it has drawn.
    {:ok, _window_id} = Backend.await_frame(runtime, id, 30_000)
    {:ok, runtime}
  end

  # For what the window system tells nobody.
  defp eventually(condition, tries \\ 200) do
    cond do
      condition.() -> true
      tries == 0 -> false
      true -> Process.sleep(25) && eventually(condition, tries - 1)
    end
  end

  defp flush_told do
    receive do
      {:told, _pid, _message} -> flush_told()
    after
      0 -> :ok
    end
  end

  # ── Input ─────────────────────────────────────────────────────────────────

  defp click_at(id, x, y, modifiers) do
    {:ok, runtime} = GPUI.runtime(id)
    {:ok, _window_id} = Backend.await_frame(runtime, id, 5_000)

    for kind <- ["down", "up"] do
      numbers = [x, y, 0.0, 0.0, 1.0]
      {:ok, _ok} = Backend.inject_input(runtime, id, [kind, "left", ""], numbers, modifiers)
    end

    :ok
  end

  defp queue(runtime, id, numbers) do
    for number <- numbers, do: {:ok, _ok} = Backend.inject_event(runtime, click(id, number))
  end

  defp click(id, tag), do: %{type: :click, window_id: id, event: Tag.encode(tag)}

  # ── Text ──────────────────────────────────────────────────────────────────

  # Numbered words: a piece that is missing, doubled or moved shows.
  defp numbered(length) do
    1..length |> Enum.map_join(" ", &"w#{&1}") |> String.slice(0, length)
  end

  defp keys(text), do: text |> String.graphemes() |> Enum.map(&key/1)

  # Types into the field, and returns the keys its window got. hob has to do right by these: on a
  # busy machine the X server may repeat a key, and that isn't hob's fault. One that is missing
  # isn't either, but then the test means nothing.
  defp type(keys, delay) do
    watch = Linux.watch_keys!(Linux.window_id!("field"))
    Linux.press_fast!(keys, delay)
    got = Linux.watched_keys(watch, length(keys))
    missing = for {:del, some} <- List.myers_difference(keys, got), do: some
    assert missing == [], "the X server never gave the window these keys"
    got
  end

  # After every seventh character a wrong one, taken back at once: the same text comes twice.
  defp with_corrections(text) do
    text |> keys() |> Enum.chunk_every(7) |> Enum.flat_map(&(&1 ++ ["x", "BackSpace"]))
  end

  # The text after each of the keys that changed it: BackSpace does nothing in an empty field.
  defp texts(keys) do
    ["" | texts] =
      keys
      |> Enum.scan("", fn
        "BackSpace", text -> String.slice(text, 0..-2//1)
        "space", text -> text <> " "
        key, text -> text <> key
      end)
      |> then(&Enum.dedup(["" | &1]))

    texts
  end

  defp key(" "), do: "space"
  defp key(character), do: character

  defp wait_for_text(last, newest \\ nil) do
    receive do
      {:text, text} ->
        if String.ends_with?(text, last), do: text, else: wait_for_text(last, text)
    after
      20_000 -> flunk("the field never got the end of the text; it got #{inspect(newest)}")
    end
  end

  defp common_start(a, b), do: binary_part(a, 0, :binary.longest_common_prefix([a, b]))
end
