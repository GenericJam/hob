defmodule Hob.Windows.ChatRangeE2ETest do
  # A chat: its collection hangs at the bottom, and loads older messages when somebody scrolls up.
  use Hob.TestSupport.Desktop.WindowCase, async: false

  import Hob.Template, only: [sigil_HOB: 2]
  import Hob.TestSupport.Desktop.EventCase

  alias Hob.UI
  alias Hob.Windows

  # 6 of 40 points in 240.
  @tag x11()
  test "the last rows, the rows after a scroll, and rows added at either end", %{windows: windows} do
    live = live(windows, %{messages: Enum.to_list(1..40)}, &chat/1, &change/2)
    assert settled(live) == %{first: 34, last: 40}

    # At the end it stays there.
    tell(windows, {:messages, Enum.to_list(1..42)})
    assert hear() == %{first: 36, last: 42}
    tell(windows, {:messages, Enum.to_list(-9..42)})
    assert hear() == %{first: 46, last: 52}

    scroll_to_top(live)
    place = element(live.id, "message--9")

    # Scrolled away from the end it stays at the message that is read.
    tell(windows, {:messages, Enum.to_list(-29..42)})
    assert hear() == %{first: 20, last: 26}
    drawn(windows, live.id)
    now = element(live.id, "message--9")
    assert {now.x, now.y} == {place.x, place.y}

    tell(windows, {:messages, Enum.to_list(-29..45)})
    drawn(windows, live.id)
    refute_received {:told, {:range, :rows, _range}}
  end

  for where <- ["at the end", "at the top"] do
    @tag x11()
    test "after a crash the new process is told the rows: #{where}", %{windows: windows} do
      live = live(windows, %{messages: Enum.to_list(1..40)}, &chat/1, &change/2)
      last = settled(live)
      before = if unquote(where) == "at the top", do: scroll_to_top(live), else: last
      assert before.last - before.first == 6

      pid = Windows.whereis(windows, :live)
      monitor = Process.monitor(pid)
      Process.exit(pid, :kill)
      assert_receive {:DOWN, ^monitor, :process, ^pid, :killed}, 30_000
      assert hear() == before
    end
  end

  @tag x11()
  test "fewer messages than fit, none, and the first", %{windows: windows} do
    live = live(windows, %{messages: [1, 2]}, &chat/1, &change/2)
    assert settled(live) == %{first: 0, last: 2}
    wheel(live, "chat", 200)
    drawn(windows, live.id)
    refute_received {:told, {:range, :rows, _range}}

    tell(windows, {:messages, []})
    assert hear() == %{first: 0, last: 0}
    tell(windows, {:messages, [1]})
    assert hear() == %{first: 0, last: 1}
  end

  @tag x11()
  test "older messages are loaded as the top comes near", %{windows: windows} do
    older = fn
      {:range, :rows, %{first: first, last: last}}, %{messages: [oldest | _rest] = messages}
      when first < 5 and last > first and oldest > -100 ->
        %{messages: Enum.to_list((oldest - 20)..(oldest - 1)) ++ messages}

      event, assigns ->
        change(event, assigns)
    end

    live = live(windows, %{messages: Enum.to_list(1..40)}, &chat/1, older)
    settled(live)
    assert [1 | _messages] = assigns(windows, :live).messages
    wheel(live, "chat", 5_000)
    assert eventually(fn -> hd(assigns(windows, :live).messages) < 1 end)
  end

  defp chat(assigns) do
    ~HOB"""
    <div class="w-full h-full bg-white">
      <UI.virtual_collection id="chat" label="Chat" alignment="bottom" on_range={:rows} class="h-[240px]">
        <UI.virtual_item :for={n <- @messages} id={"message-#{n}"}>
          <div class="h-[40px]"><text>{n}</text></div>
        </UI.virtual_item>
      </UI.virtual_collection>
    </div>
    """
  end

  defp change({:messages, messages}, _assigns), do: %{messages: messages}
  defp change(_event, _assigns), do: %{}

  defp tell(windows, message), do: send(Windows.whereis(windows, :live), message)

  defp hear do
    assert_receive {:told, {:range, :rows, range}}, 30_000
    range
  end

  # Farther than there is anything. Every range on the way is one of the messages there are.
  defp scroll_to_top(live) do
    wheel(live, "chat", 5_000)
    assert_receive {:told, {:range, :rows, %{first: 0, last: 6} = top}}, 30_000
    drawn(live.windows, live.id)
    for range <- ranges(), do: assert(range.first < range.last)
    top
  end

  defp ranges do
    receive do
      {:told, {:range, :rows, range}} -> [range | ranges()]
    after
      0 -> []
    end
  end

  # The newest, once everything so far is on the screen.
  defp settled(live) do
    range = hear()
    drawn(live.windows, live.id)
    newest(range)
  end

  defp newest(range) do
    receive do
      {:told, {:range, :rows, newer}} -> newest(newer)
    after
      0 -> range
    end
  end
end
