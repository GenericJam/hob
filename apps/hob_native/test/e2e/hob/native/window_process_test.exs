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

  setup do
    %{windows: start_supervised!({Windows, native: GPUI})}
  end

  describe "fast typing in a controlled field" do
    for field <- [:component, :primitive] do
      @tag @x11
      test "ends as it was typed, beside a busy window: #{field}", %{windows: windows} do
        store = start_supervised!({Agent, fn -> "" end})
        id = open_field(windows, %{field: unquote(field), slow: 5, store: store})
        busy = open_busy(windows)
        :ok = Windows.focus(windows, :field)

        text = numbered(1_000)
        type_with_corrections(text)

        assert_receive {:text, ^text}, 60_000
        assert shown(windows, id) == text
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
      :ok = Windows.focus(windows, :field)

      text = numbered(60)
      Linux.type_fast!(text, 20)
      # The field is ahead of the app by now.
      assert shown_now(id) == text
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

        :ok = Windows.focus(windows, :field)
        Linux.type_fast!("a1b2c3d4e5f6g7h8i9", 20)
        # The last letter comes in the last edit but one.
        assert_receive {:text, "abcdefghi"}, 10_000

        assert shown(windows, id) == "abcdefghi"
        assert assigns(windows, :field).text == "abcdefghi"
      end
    end

    # The window goes away with its process, so what is typed until the new one is there goes to
    # no window. That is all that may be missing.
    @tag @x11
    test "loses one piece when its window's process is killed, and mixes nothing up",
         %{windows: windows} do
      store = start_supervised!({Agent, fn -> "" end})
      # This field's caret starts after the text it is given.
      open_field(windows, %{field: :primitive, slow: 30, store: store})
      :ok = Windows.focus(windows, :field)
      pid = Windows.whereis(windows, :field)

      text = numbered(400)
      typing = Task.async(fn -> Linux.type_fast!(text, 20) end)
      assert_receive {:text, <<_::binary-size(100), _rest::binary>>}, 20_000
      Process.exit(pid, :kill)
      Task.await(typing, 60_000)

      last = String.slice(text, -40, 40)
      got = wait_for_text(last)
      assert Windows.whereis(windows, :field) != pid
      assert assigns(windows, :field).text == got

      kept = String.length(common_start(text, got))
      assert String.ends_with?(text, String.slice(got, kept..-1//1))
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
      assert gone?("goes")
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

    # What `Hob.Windows` does about a process that dies in open/4: close, and open the same ID
    # again, while the first call may still be running.
    @tag @x11
    test "a process killed while it opens a window leaves nothing behind", %{id: id} do
      for delay <- Enum.concat(0..20, 25..100//25) do
        {pid, monitor} =
          spawn_monitor(fn ->
            GPUI.open(id, options("killed"), frame(1), self())
            Process.sleep(:infinity)
          end)

        Process.sleep(delay)
        Process.exit(pid, :kill)
        assert_receive {:DOWN, ^monitor, :process, ^pid, :killed}
        assert GPUI.close(id) in [:ok, {:error, :unknown_window}]

        assert GPUI.open(id, options("after"), frame(1), self()) == :ok
        assert GPUI.update(id, frame(2)) == :ok
        {:ok, runtime} = GPUI.runtime(id)
        assert {:ok, _window_id} = Backend.await_frame(runtime, id, 5_000)
        assert GPUI.close(id) == :ok
      end

      assert gone?("killed")
      assert gone?("after")
    end
  end

  test "menus say that they can't be shown yet", %{windows: windows} do
    defmodule WithMenus do
      use Hob.Window

      @impl Hob.Window
      def render(_assigns), do: ~HOB"<div></div>"

      @impl Hob.Window
      def menus(_assigns), do: [{"File", [Hob.Menu.item("Save", :save)]}]
    end

    log = capture_log(fn -> {:ok, _id, _pid} = Windows.open(windows, :menus, WithMenus) end)
    assert log =~ "has menus, which can't be shown yet"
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
    pid
  end

  defp assigns(windows, name),
    do: Enum.find(Windows.list(windows, timeout: 30_000), &(&1.name == name)).assigns

  defp focused(windows), do: for(%{focused: true, name: name} <- Windows.list(windows), do: name)

  # What the field shows once the app's answer to the last edit is drawn. The window's process
  # has sent that when it answers `assigns/2`.
  defp shown(windows, id) do
    %{} = assigns(windows, :field)
    {:ok, runtime} = GPUI.runtime(id)
    {:ok, _window_id} = Backend.await_frame(runtime, id, 5_000)
    shown_now(id)
  end

  defp shown_now(id) do
    {:ok, runtime} = GPUI.runtime(id)
    {:ok, layout} = Backend.inspect_layout(runtime, id)
    Enum.find(layout.elements, &(&1.id == "field")).value
  end

  defp gone?(title), do: Linux.window_presence!(nil, title).window == :missing

  defp options(title),
    do: %{title: title, size: {200, 100}, min_size: nil, resizable: true, chrome: :system}

  defp frame(number) do
    text = %{type: :text, attrs: %{}, children: ["#{number}"]}
    %{tree: %{type: :div, attrs: %{}, children: [text]}, menus: []}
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

  # After every seventh character a wrong one, taken back at once: the same text comes twice.
  defp type_with_corrections(text) do
    text
    |> String.graphemes()
    |> Enum.chunk_every(7)
    |> Enum.flat_map(&(Enum.map(&1, fn key -> key(key) end) ++ ["x", "BackSpace"]))
    |> Linux.press_fast!(10)
  end

  defp key(" "), do: "space"
  defp key(character), do: character

  defp wait_for_text(last) do
    receive do
      {:text, text} -> if String.ends_with?(text, last), do: text, else: wait_for_text(last)
    after
      20_000 -> flunk("the field never got the end of the text")
    end
  end

  defp common_start(a, b), do: binary_part(a, 0, :binary.longest_common_prefix([a, b]))
end
