defmodule Hob.Windows.ShortcutsE2ETest do
  use Hob.TestSupport.Desktop.WindowCase, async: false

  alias Hob.Socket
  alias Hob.TestSupport.Desktop.Linux
  alias Hob.Windows

  @plain %{modifiers: []}

  defmodule Keys do
    @moduledoc "Has the `:shortcuts` and `:menus` it is given. `{:set, assigns}` changes any."
    use Hob.Window

    @impl Hob.Window
    def mount(args, socket) do
      defaults = %{shortcuts: [], menus: [], text: "", focus: 0}
      {:ok, Socket.assign(socket, Map.merge(defaults, args))}
    end

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div class="flex flex-col w-full h-full bg-white text-black">
        <Hob.UI.button id="button" label="Button" on_click={:button} />
        <Hob.UI.input id="field" label="Text" focus_request={@focus} value={@text} on_change={:text} />
      </div>
      """
    end

    @impl Hob.Window
    def shortcuts(assigns), do: assigns.shortcuts

    @impl Hob.Window
    def menus(assigns), do: assigns.menus

    @impl Hob.Window
    def handle_info({:window, _what, _value}, socket), do: {:noreply, socket}
    def handle_info({:set, assigns}, socket), do: {:noreply, Socket.assign(socket, assigns)}

    def handle_info({:window, :focus}, socket) do
      send(socket.assigns.test, :focused)
      {:noreply, socket}
    end

    def handle_info(message, socket) do
      send(socket.assigns.test, {:heard, message})

      socket =
        if match?({:change, :text, _text}, message), do: write(socket, message), else: socket

      {:noreply, socket}
    end

    defp write(socket, {:change, :text, text}), do: Socket.assign(socket, :text, text)
  end

  defp open_keys(windows, args) do
    {:ok, id, pid} = open(windows, :keys, Keys, args)
    assert_receive :focused, 5_000
    {id, pid}
  end

  # On the screen too: a field has the focus once it is drawn.
  defp set(windows, {id, pid}, assigns) do
    send(pid, {:set, assigns})
    %{} = assigns(windows, :keys)
    await_drawn(id)
  end

  # Every key of a list, so that one that does nothing shows as well.
  defp press(keys), do: Linux.press_fast!(keys, 20)

  defp heard do
    receive do
      {:heard, message} -> [message | heard()]
    after
      300 -> []
    end
  end

  @tag x11()
  test "a key sends its tag as a click, whatever the tag and the key", %{windows: windows} do
    tag = {:open, <<255, 0, "caf", 233>>, self()}

    open_keys(windows, %{
      shortcuts: [
        {"primary-r", tag},
        {"alt-left", :back},
        {"f2", :rename},
        {"primary-!", :sign},
        {"primary--", :smaller},
        {"primary-shift-n", :new},
        {"primary-c", :copy}
      ]
    })

    press(~w(ctrl+r r alt+Left F2 ctrl+! ctrl+- ctrl+shift+n ctrl+n ctrl+c))

    assert heard() ==
             for(
               tag <- [tag, :back, :rename, :sign, :smaller, :new, :copy],
               do: {:click, tag, @plain}
             )
  end

  @tag x11()
  test "a text field that has the focus keeps what types and edits", %{windows: windows} do
    shortcuts = [{"r", :rotate}, {"primary-a", :all}, {"primary-r", :refresh}, {"escape", :leave}]
    keys = open_keys(windows, %{shortcuts: shortcuts})
    press(~w(r ctrl+a))
    assert heard() == [{:click, :rotate, @plain}, {:click, :all, @plain}]

    set(windows, keys, %{focus: 1})
    press(~w(r ctrl+a ctrl+r))
    assert heard() == [{:change, :text, "r"}, {:click, :refresh, @plain}]
  end

  defmodule Fields do
    @moduledoc "Every kind of thing to write in. `{:focus, id}` gives one the focus."
    use Hob.Window

    alias Hob.Text

    @impl Hob.Window
    def mount(args, socket) do
      {:ok, buffer} = Text.Buffer.new("one")
      {:ok, Socket.assign(socket, Map.put(args, :buffer, buffer))}
    end

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div class="flex flex-col w-full h-full bg-white text-black">
        <Hob.UI.input id="input" label="Text" value="" on_change={:typed} />
        <Hob.UI.input id="textarea" label="Text" multiline={true} submit_policy="newline" value="" on_change={:typed} />
        <text_input id="primitive" value="" on_change={:typed} />
        <Hob.UI.combobox id="combobox" label="Language" value="a" options={["a", "b"]} on_change={:typed} />
        <text_surface id="surface" class="w-full h-[40px]" buffer={@buffer} />
      </div>
      """
    end

    @impl Hob.Window
    def shortcuts(assigns), do: assigns.shortcuts

    @impl Hob.Window
    def handle_info({:focus, id}, socket), do: {:noreply, Socket.focus(socket, id)}

    def handle_info({:click, tag, _info}, socket) do
      send(socket.assigns.test, {:heard, tag})
      {:noreply, socket}
    end

    def handle_info(_told, socket), do: {:noreply, socket}
  end

  for priority <- [:control, :window] do
    @tag x11()
    test "function keys with priority #{priority} work in every field, and what types doesn't", %{
      windows: windows
    } do
      keys = ~w(F1 F5 F8 F12 shift+F5)
      typing = ~w(r 5 space BackSpace Delete Left Right Home End Page_Up Page_Down)

      shortcuts =
        for key <- keys ++ typing,
            do: {plain(key), key, priority: unquote(priority)}

      {:ok, id, pid} = open(windows, :fields, Fields, %{shortcuts: shortcuts})

      for field <- ~w(input textarea primitive surface combobox) do
        reach(field, id, pid)
        press(keys)
        assert {field, heard()} == {field, keys}
        press(typing)
        assert {field, heard()} == {field, []}
      end
    end
  end

  # `Hob.Socket.focus/2` is for fields only. The one in a combobox is there while it is open.
  defp reach("combobox", id, pid) do
    reach("primitive", id, pid)
    press(~w(Tab Down))
    await_drawn(id)
  end

  defp reach(field, id, pid) do
    send(pid, {:focus, field})
    await_drawn(id)
    assert eventually(fn -> element(id, field).focused end), field
  end

  defp plain(key) do
    key
    |> String.downcase()
    |> String.replace("shift+", "shift-")
    |> String.replace("page_", "page")
  end

  # What a text field does with these on Linux: moves the caret, selects, deletes, undoes.
  @editing ~w(ctrl+a ctrl+c ctrl+x ctrl+v ctrl+z ctrl+y ctrl+shift+z ctrl+Left ctrl+Right
              ctrl+shift+Left ctrl+shift+Right ctrl+Home ctrl+End ctrl+shift+Home ctrl+shift+End
              ctrl+BackSpace ctrl+Delete ctrl+Insert shift+Insert shift+Delete shift+Left
              shift+Right shift+Home shift+End Left Right Home End BackSpace Delete)

  for priority <- [:control, :window] do
    @tag x11()
    test "no shortcut with priority #{priority} takes a key a text field edits with", %{
      windows: windows
    } do
      others = ~w(ctrl+f alt+Left ctrl+alt+q)
      all = ["ctrl+Return" | @editing] ++ others
      shortcuts = for key <- all, do: {shortcut(key), key, priority: unquote(priority)}
      keys = open_keys(windows, %{shortcuts: shortcuts})

      # Without a field every one of them is the window's.
      press(all)
      assert clicked(heard()) == all

      set(windows, keys, %{focus: 1})
      press(["a", "b" | all])
      # Enter submits in a field, with Ctrl too, unless the window asks for it first.
      enter = if unquote(priority) == :window, do: ["ctrl+Return"], else: []
      assert clicked(heard()) == enter ++ others
    end
  end

  defp shortcut(key) do
    key
    |> String.downcase()
    |> String.replace("ctrl+", "primary-")
    |> String.replace("return", "enter")
    |> String.replace("+", "-")
  end

  defp clicked(heard), do: for({:click, tag, _info} <- heard, do: tag)

  @tag x11()
  test "they come, change and go with the assigns", %{windows: windows} do
    keys = open_keys(windows, %{})
    press(~w(y))
    assert heard() == []

    set(windows, keys, %{shortcuts: [{"y", {:answer, 1}}]})
    press(~w(y))
    assert heard() == [{:click, {:answer, 1}, @plain}]

    set(windows, keys, %{shortcuts: [{"n", :no}, {"y", {:answer, 2}}]})
    press(~w(y n))
    assert heard() == [{:click, {:answer, 2}, @plain}, {:click, :no, @plain}]

    set(windows, keys, %{shortcuts: []})
    press(~w(y n))
    assert heard() == []
  end

  @tag x11()
  test "a menu item has its shortcut while it can be chosen", %{windows: windows} do
    file = &[{"File", [Hob.Menu.item("Save", :save, key: "primary-s", disabled: &1)]}]
    keys = open_keys(windows, %{menus: file.(false)})
    press(~w(ctrl+s))
    assert heard() == [{:click, :save, @plain}]

    set(windows, keys, %{menus: file.(true)})
    press(~w(ctrl+s))
    assert heard() == []

    # A function key types nothing, so a text field doesn't keep it.
    set(windows, keys, %{
      focus: 1,
      menus: [{"View", [Hob.Menu.item("Refresh", :refresh, key: "f5")]}]
    })

    press(~w(F5))
    assert heard() == [{:click, :refresh, @plain}]
  end

  @tag x11()
  test "a key held down says that it repeats, and Space doesn't repeat", %{windows: windows} do
    open_keys(windows, %{shortcuts: [{"right", :next}, {"space", :scan}]})
    window = Linux.window_id!("keys")

    Linux.hold_key!(window, "Right", 1_200)
    assert [{:click, :next, @plain} | [_again | _more] = repeats] = heard()
    assert Enum.uniq(repeats) == [{:click, :next, %{modifiers: [], repeat: true}}]

    Linux.hold_key!(window, "space", 1_200)
    assert heard() == [{:click, :scan, @plain}]
  end

  defmodule Scrolls do
    @moduledoc "A box that scrolls, with what is asked for in it, and a dialog with another. As `Keys` otherwise."
    use Hob.Window

    @scrolls %{shortcuts: [], menus: [], button: false, field: false, focus: 0, asking: false}

    @impl Hob.Window
    def mount(args, socket),
      do: {:ok, Socket.assign(socket, Map.merge(@scrolls, args))}

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div class="flex flex-col w-full h-full">
        <div id="box" class="h-[200px] overflow-y-auto">
          <Hob.UI.button :if={@button} id="inside" label="Inside" on_click={:inside} />
          <Hob.UI.input :if={@field} id="inside-field" label="Text" focus_request={@focus} value="ab" on_change={:text} />
          <div :for={n <- 1..20} id={"row-#{n}"} class="h-[30px] shrink-0"><text>Row {n}</text></div>
        </div>
        <Hob.UI.Overlay.dialog id="ask" open={@asking} title="Terms" width={300} on_change={:asking}>
          <:content><div id="terms" class="h-[100px] overflow-y-auto">
            <Hob.UI.button id="agree" label="Agree" on_click={:agree} />
            <div :for={n <- 1..20} id={"term-#{n}"} class="h-[30px] shrink-0"><text>Term {n}</text></div>
          </div>
          </:content></Hob.UI.Overlay.dialog>
      </div>
      """
    end

    @impl Hob.Window
    def shortcuts(assigns), do: assigns.shortcuts

    @impl Hob.Window
    def menus(assigns), do: assigns.menus

    @impl Hob.Window
    def handle_info({:window, :focus}, socket) do
      send(socket.assigns.test, :focused)
      {:noreply, socket}
    end

    def handle_info({:window, _what, _value}, socket), do: {:noreply, socket}
    def handle_info({:set, assigns}, socket), do: {:noreply, Socket.assign(socket, assigns)}

    def handle_info(message, socket) do
      send(socket.assigns.test, {:heard, message})
      {:noreply, socket}
    end
  end

  describe "in something that scrolls" do
    setup %{windows: windows} do
      {:ok, id, pid} = open(windows, :keys, Scrolls, %{test: self()})
      assert_receive :focused, 5_000
      await_drawn(id)
      %{window: {id, pid}}
    end

    @scroll_keys ~w(down pagedown end space)

    defp top(id), do: element(id, "row-1").y

    # How far each key scrolls, from the top.
    defp scrolled(id, keys) do
      for key <- keys do
        press_keys(id, ["home"])
        before = top(id)
        press_keys(id, [key])
        {key, before - top(id)}
      end
    end

    test "the app's shortcut goes before scrolling, with the focus anywhere", context do
      %{windows: windows, window: {id, _pid} = window} = context
      shortcuts = for key <- @scroll_keys, do: {key, key}

      # Nowhere.
      set(windows, window, %{shortcuts: shortcuts})
      press_keys(id, @scroll_keys)
      assert clicked(heard()) == @scroll_keys

      # On the box itself.
      press_keys(id, ["tab"])
      before = top(id)
      press_keys(id, @scroll_keys)
      assert clicked(heard()) == @scroll_keys
      assert top(id) == before

      # On a button in it, which keeps its Space.
      set(windows, window, %{button: true})
      press_keys(id, ["tab"])
      before = top(id)
      press_keys(id, @scroll_keys)
      assert clicked(heard()) == ["down", "pagedown", "end", :inside]
      assert top(id) == before
    end

    test "without one that counts it scrolls, and a menu item counts too", context do
      %{windows: windows, window: {id, _pid} = window} = context
      press_keys(id, ["tab"])

      moved = scrolled(id, @scroll_keys)
      assert Enum.all?(moved, fn {_key, by} -> by > 0 end), inspect(moved)
      assert clicked(heard()) == []

      set(windows, window, %{menus: [{"Mail", [Hob.Menu.item("Next", :next, key: "down")]}]})
      assert [{"down", 0.0}, {"pagedown", by}] = scrolled(id, ["down", "pagedown"])
      assert by > 0
      assert clicked(heard()) == [:next]

      item = Hob.Menu.item("Next", :next, key: "down", disabled: true)
      set(windows, window, %{menus: [{"Mail", [item]}]})
      assert [{"down", by}] = scrolled(id, ["down"])
      assert by > 0
      assert clicked(heard()) == []

      # macOS keeps the key of an item it has had: the window's own shortcut is heard all the same.
      for menus <- [[{"Mail", [item]}], []] do
        set(windows, window, %{menus: menus, shortcuts: [{"down", :own}]})
        assert [{"down", 0.0}] = scrolled(id, ["down"])
        assert clicked(heard()) == [:own]
      end
    end

    test "a text field in it keeps the key from the app, and it scrolls", context do
      %{windows: windows, window: {id, _pid} = window} = context
      set(windows, window, %{field: true, focus: 1, shortcuts: [{"down", :next}]})
      before = top(id)
      press_keys(id, ["down"])
      assert clicked(heard()) == []
      assert before - top(id) == 40.0
    end

    test "a shortcut that rests behind a dialog leaves the key to what scrolls in it", context do
      %{windows: windows, window: {id, _pid} = window} = context
      set(windows, window, %{asking: true, shortcuts: [{"down", :next}]})
      term = fn -> element(id, "term-1").y end
      # Until it is open all the way.
      assert eventually(fn -> term.() == (Process.sleep(50) && term.()) end)
      press_keys(id, ["tab"])

      before = term.()
      press_keys(id, ["down"])
      assert clicked(heard()) == []
      assert before - term.() == 40.0

      set(windows, window, %{shortcuts: [{"down", :next, in_dialog: true}]})
      before = term.()
      press_keys(id, ["down"])
      assert clicked(heard()) == [:next]
      assert term.() == before
    end
  end

  test "a focused button keeps Space, unless the window has asked for it", %{windows: windows} do
    {id, _pid} = keys = open_keys(windows, %{shortcuts: [{"space", :mark}]})
    press_keys(id, ~w(tab space))
    assert heard() == [{:click, :button, @plain}]

    set(windows, keys, %{shortcuts: [{"space", :mark, priority: :window}]})
    press_keys(id, ~w(space))
    assert heard() == [{:click, :mark, @plain}]
  end

  @tag x11()
  test "the window that has the focus hears its own, and the next process its new ones", %{
    windows: windows
  } do
    gate = start_supervised!({Agent, fn -> [{"f5", :first}] end})
    mount = fn -> Agent.get(gate, & &1) end

    defmodule Reads do
      use Hob.Window

      @impl Hob.Window
      def mount(args, socket),
        do: {:ok, Hob.Socket.assign(socket, Map.put(args, :shortcuts, args.read.()))}

      @impl Hob.Window
      def render(_assigns), do: ~HOB"<div></div>"

      @impl Hob.Window
      def shortcuts(assigns), do: assigns.shortcuts

      @impl Hob.Window
      def handle_info({:window, _what, _value}, socket), do: {:noreply, socket}

      def handle_info(message, socket) do
        send(socket.assigns.test, {:heard, message})
        {:noreply, socket}
      end
    end

    {:ok, id, pid} = open(windows, :reads, Reads, %{read: mount})
    assert_receive {:heard, {:window, :focus}}, 5_000
    open_keys(windows, %{shortcuts: [{"f5", :other}]})
    press(~w(F5))
    assert heard() == [{:click, :other, @plain}]

    :ok = Windows.focus(windows, :reads)
    assert_receive {:heard, {:window, :focus}}, 5_000
    press(~w(F5))
    assert heard() == [{:click, :first, @plain}]

    Agent.update(gate, fn _first -> [{"f5", :second}, {"f6", :more}] end)
    Process.exit(pid, :kill)
    assert_receive {:heard, {:window, :focus}}, 5_000
    await_drawn(id)
    press(~w(F5 F6))
    assert heard() == [{:click, :second, @plain}, {:click, :more, @plain}]
  end
end
