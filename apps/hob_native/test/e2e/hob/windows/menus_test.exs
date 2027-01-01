defmodule Hob.Windows.MenusE2ETest do
  use Hob.TestSupport.Desktop.WindowCase, async: false

  import Hob.Menu, only: [item: 2, item: 3, submenu: 2]

  require Hob.Icon

  alias Hob.Native.Backend
  alias Hob.Native.GPUI
  alias Hob.TestSupport.Desktop.Linux
  alias Hob.TestSupport.Desktop.Told
  alias Hob.Windows

  defmodule Editor do
    @moduledoc "Has the `:menus` it is given and a field. `{:set, assigns}` changes any."
    use Hob.Window

    @defaults %{text: "", focus: 0, close: :close, asking: false, shortcuts: []}

    @impl Hob.Window
    def mount(args, _session, socket),
      do: {:ok, assign(socket, Map.merge(@defaults, args))}

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div id="all" class="flex flex-col w-full h-full bg-white text-black">
        <Hob.UI.input id="field" label="Text" focus_request={@focus} value={@text} on_change={:text} />
        <Hob.UI.Overlay.dialog id="ask" open={@asking} title="Really delete?" on_change={:asking}>
          <:content><text>It is gone then.</text></:content>
        </Hob.UI.Overlay.dialog>
      </div>
      """
    end

    @impl Hob.Window
    def menus(assigns), do: assigns.menus

    @impl Hob.Window
    def shortcuts(assigns), do: assigns.shortcuts

    @impl Hob.Window
    def handle_close(socket) do
      send(socket.assigns.test, :asked_to_close)
      {socket.assigns.close, socket}
    end

    @impl Hob.Window
    def handle_info({:window, :focus}, socket) do
      send(socket.assigns.test, :focused)
      {:noreply, socket}
    end

    def handle_info({:window, _what, _value}, socket), do: {:noreply, socket}
    def handle_info({:set, assigns}, socket), do: {:noreply, assign(socket, assigns)}

    def handle_info(message, socket) do
      send(socket.assigns.test, {:heard, message})

      text =
        if match?({:change, :text, _}, message), do: elem(message, 2), else: socket.assigns.text

      {:noreply, assign(socket, :text, text)}
    end
  end

  defp open_editor(windows, menus, args \\ %{}) do
    {:ok, id, pid} = open(windows, :editor, Editor, Map.put(args, :menus, menus))
    assert_receive :focused, 5_000
    await_drawn(id)
    {id, pid}
  end

  defp set(windows, {id, pid}, assigns) do
    send(pid, {:set, assigns})
    %{} = assigns(windows, :editor)
    await_drawn(id)
  end

  defp press(keys), do: Linux.press_fast!(keys, 100)

  defp heard do
    receive do
      {:heard, message} -> [message | heard()]
    after
      500 -> []
    end
  end

  defp clicked, do: for({:click, tag, %{modifiers: []}} <- heard(), do: tag)

  # These and no others, in this order. A slow machine has time for each.
  defp assert_clicked(tags) do
    for tag <- tags do
      assert_receive {:heard, {:click, heard, %{modifiers: []}}}, 10_000
      assert heard == tag
    end

    assert clicked() == []
  end

  @tag x11()
  test "a letter opens a menu, and a letter chooses in it, with any tag", %{windows: windows} do
    tag = {:open, <<255, 0, "caf", 233>>, 1.5}

    more = [item("Deep", :deep), item("Off", :off, disabled: true)]
    items = [item("Open", tag), item("Never", :never, disabled: true), submenu("More", more)]
    open_editor(windows, [{"File", items}, {"View", [item("Zoom in", :zoom_in)]}])

    press(~w(alt+f o))
    assert_clicked([tag])
    press(~w(alt+f m d))
    assert_clicked([:deep])
    # Alt alone gives the bar the keyboard. The right arrow goes to the next menu.
    press(~w(alt Right Down Return))
    assert_clicked([:zoom_in])
    # What is disabled can't be chosen, and Escape leaves the menus.
    press(~w(alt+f n Escape alt+f m o Escape Escape Escape))
    assert clicked() == []
  end

  @tag x11()
  test "an item that is disabled or gone does nothing in a menu that is still open", %{
    windows: windows
  } do
    file = fn items -> [{"File", items ++ [item("Print", :print)]}] end
    editor = open_editor(windows, file.([item("Open", :open)]))

    for menus <- [file.([item("Open", :open, disabled: true)]), file.([])] do
      set(windows, editor, %{menus: file.([item("Open", :open)])})
      press(~w(alt+f))
      set(windows, editor, %{menus: menus})
      press(~w(o))
      assert clicked() == []
      press(~w(Escape Escape alt+f p))
      assert_clicked([:print])
    end
  end

  @tag x11()
  test "behind a dialog the page's keys rest, and Close and the dialog's own go on", %{
    windows: windows
  } do
    items = [item("Save", :save, key: "primary-s"), item("Yes", :yes, key: "f5", in_dialog: true)]
    shortcuts = [{"delete", :trash}, {"r", :r, priority: :window}, {"y", :y, in_dialog: true}]
    args = %{shortcuts: shortcuts, close: :stay}
    editor = open_editor(windows, [{"File", items}, :window], args)
    keys = ~w(ctrl+s F5 Delete r y ctrl+w)

    press(keys)
    assert_clicked([:save, :yes, :trash, :r, :y])
    assert_received :asked_to_close

    set(windows, editor, %{asking: true})
    press(keys)
    assert_clicked([:yes, :y])
    assert_received :asked_to_close

    press(~w(Escape))
    assert_receive {:heard, {:change, :asking, false}}, 5_000
    set(windows, editor, %{asking: false})
    press(~w(ctrl+s Delete))
    assert_clicked([:save, :trash])
  end

  @tag x11()
  test "the bar and its menus grow with the UI scale", %{windows: windows} do
    menus = [{"File", [item("Open", :open), submenu("More", [item("Deep", :deep)])]}]
    :ok = Windows.set_ui_scale(windows, 1)
    {id, _pid} = editor = open_editor(windows, menus)
    bar = element(id, "all").y

    for scale <- [1.5, 2] do
      :ok = Windows.set_ui_scale(windows, scale)
      set(windows, editor, %{})
      assert eventually(fn -> abs(element(id, "all").y - bar * scale) <= 2 end)
      press(~w(alt+f m d))
      assert_clicked([:deep])
    end
  end

  @tag x11()
  test "the bar follows the assigns, and is gone without menus", %{windows: windows} do
    file = fn items -> [{"File", for(item <- items, do: item(item, item))}] end
    {id, _pid} = editor = open_editor(windows, file.(["One"]))
    below = element(id, "all").y
    assert below > 10

    set(windows, editor, %{menus: file.(["One", "Two"])})
    press(~w(alt+f t))
    assert_clicked(["Two"])

    set(windows, editor, %{menus: []})
    assert eventually(fn -> element(id, "all").y == 0.0 end)
    press(~w(alt+f t))
    assert clicked() == []
  end

  @tag x11()
  test "with the mouse, and the keys held come along", %{windows: windows} do
    {id, _pid} = open_editor(windows, [{"File", [item("Open", :open)]}])
    window = Linux.window_id!("editor")
    closed = below_bar(id)
    Linux.click!(window, 16, 12)
    assert eventually(fn -> below_bar(id) != closed end)
    Linux.keys!(down: "shift")
    # The first item is right below the title.
    Linux.click!(window, 40, 45)
    Linux.keys!(up: "shift")
    assert_receive {:heard, {:click, :open, %{modifiers: [:shift]}}}, 5_000
  end

  @tag x11()
  test "the Edit menu works on the field that has the focus, and else is a click", %{
    windows: windows
  } do
    editor = open_editor(windows, [:edit], %{text: "words"})
    press(~w(alt+e t ctrl+c))
    assert_clicked([:cut, :copy])

    set(windows, editor, %{focus: 1})
    press(~w(alt+e a alt+e t))
    assert heard() == [{:change, :text, ""}]
    press(~w(alt+e p alt+e u ctrl+shift+z))

    assert heard() == [
             {:change, :text, "words"},
             {:change, :text, ""},
             {:change, :text, "words"}
           ]
  end

  @tag x11()
  test "Close asks the window and Quit asks them all, by menu and by key" do
    :ok = stop_supervised(Windows)
    test = self()
    on_quit = fn -> send(test, :quit) end
    windows = start_supervised!({Windows, native: GPUI, on_quit: on_quit}, id: :quits)
    editor = open_editor(windows, [{"File", []}, :window], %{close: :stay})

    for keys <- [~w(ctrl+w), ~w(alt+f c), ~w(ctrl+q), ~w(alt+f q)] do
      press(keys)
      assert_receive :asked_to_close, 5_000
      refute_receive :asked_to_close, 200
    end

    # In a field that has the focus too.
    set(windows, editor, %{focus: 1, close: :close})
    press(~w(ctrl+q))
    assert_receive :quit, 5_000
    assert Windows.list(windows) == []
  end

  # Each menu is open when it is looked at. Only the icon of the first item is another.
  @tag x11()
  test "an item shows its icon, in the light and in the dark, at each scale", %{windows: windows} do
    bar = Hob.Icon.from_file("test/support/fixtures/wide.svg")

    menus = fn icon ->
      [{"File", [item("Open", :open, icon: icon), item("Save", :save, icon: bar)]}]
    end

    for scale <- [1, 1.5], mode <- [:light, :dark] do
      :ok = Windows.set_ui_scale(windows, scale)
      :ok = Windows.set_appearance(windows, mode)
      [with_icon, without] = for icon <- [bar, nil], do: file_menu(windows, menus.(icon))
      changed = for {one, other} <- Enum.zip(with_icon, without), one != other, do: one

      # 16 points wide and 8 high, if the menu draws it as large as a button does; a small one has 12 or 14.
      assert length(changed) in round(12 * 6 * scale * scale)..round(17 * 9 * scale * scale),
             "#{mode}, #{scale}: #{length(changed)}"

      {red, _green, _blue} = changed |> Enum.frequencies() |> Enum.max_by(&elem(&1, 1)) |> elem(0)
      assert red < 0x40 == (mode == :light)
    end
  end

  @tag x11()
  test "a checked item shows its tick, and no icon that hides it", %{windows: windows} do
    shown = fn opts ->
      file_menu(windows, [{"File", [item("Save Automatically", :auto, opts)]}])
    end

    ticked = shown.(checked: true)

    assert shown.(checked: true, icon: "save") == ticked
    assert shown.([]) != ticked
  end

  # The pixels of the window with its first menu open.
  defp file_menu(windows, menus) do
    {id, _pid} = open_editor(windows, menus)
    press(~w(alt+f))
    runtime = await_drawn(id)
    {:ok, _ok} = Backend.clock(runtime, "finish", 0, "hide")
    Process.sleep(500)
    {:ok, %{png: png}} = Backend.capture_window(await_drawn(id), id, [0.0, 0.0, 400.0, 300.0])
    {:ok, _width, _height, pixels} = Backend.decode_image(png)
    :ok = Windows.close(windows, :editor)
    assert eventually(fn -> Windows.list(windows) == [] end)
    for <<red, green, blue, _alpha <- pixels>>, do: {red, green, blue}
  end

  @tag x11()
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

  # A picture of where the first menu opens. No tree of the window has the open menu in it.
  defp below_bar(id) do
    runtime = await_drawn(id)
    {:ok, %{png: png}} = Backend.capture_window(runtime, id, [0.0, 30.0, 120.0, 60.0])
    png
  end

  # How far down the contents of a `Told` begin.
  defp top(id, title) do
    {:ok, runtime} = GPUI.runtime(id)

    # Only the frames after this say where things are, and a window that nothing happens to draws none.
    {:ok, _layout} = Backend.inspect_layout(runtime, id)
    Linux.resize!(Linux.window_id!(title), 410, 300)
    element(id, "all").y
  end
end
