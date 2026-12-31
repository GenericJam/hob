defmodule Hob.Windows.TypingE2ETest do
  use Hob.TestSupport.Desktop.WindowCase, async: false

  alias Hob.Native.Backend
  alias Hob.Native.GPUI
  alias Hob.TestSupport.Desktop.Linux
  alias Hob.Windows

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

  describe "fast typing in a controlled field" do
    for field <- [:component, :primitive, :row] do
      @tag x11()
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

    @tag x11()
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
      @tag x11()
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
      @tag x11()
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
