defmodule Hob.Test.WindowTest do
  use Hob.Test, async: true
  use ExUnitProperties

  alias Hob.Socket
  alias Hob.Test.Window
  alias Hob.Windows

  @moduletag :capture_log

  defmodule Zoomed do
    @moduledoc false
    use Hob.Window

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div><img raster={@page} /><img raster={Hob.ResourceRef.new("camera", :raster)} /></div>
      """
    end

    @impl Hob.Window
    def handle_info({:window, :ui_scale, scale}, socket),
      do: {:noreply, Socket.assign(socket, :scale, scale)}
  end

  test "a picture and a stream are in the tree as they were given" do
    page = %Hob.Picture{width: 2, height: 1, handle: make_ref()}
    window = open_window!(Zoomed, %{page: page})
    assert %{children: [first, second]} = tree(window)
    assert first.attrs.raster === page
    assert second.attrs.raster == Hob.ResourceRef.new("camera", :raster)
  end

  test "a window hears of a new UI scale, and not of one it has" do
    window = open_window!(Zoomed, %{page: nil, scale: nil})
    :ok = Windows.set_ui_scale(window.windows, 1)
    assert assigns(window).scale == nil
    :ok = Windows.set_ui_scale(window.windows, 1.5)
    assert assigns(window).scale == 1.5
    :ok = Windows.set_ui_scale(window.windows, :system)
    assert assigns(window).scale == 1.0
  end

  defmodule Notes do
    @moduledoc false
    use Hob.Window

    import Hob.Menu, only: [item: 2, item: 3, submenu: 2]

    @impl Hob.Window
    def mount(%{fail: how}, _session, _socket), do: how.()

    def mount(args, session, socket) do
      defaults = %{title: "", saved: nil, found: nil, info: nil, user: session[:user]}
      {:ok, Socket.assign(socket, Map.merge(defaults, args))}
    end

    @impl Hob.Window
    def render(%{title: "unshowable"}), do: raise("no picture")

    def render(assigns) do
      ~HOB"""
      <div id="notes">
        <text id="title">Title: {@title}</text>
        <Hob.UI.input id="input" label="Name" value={@title} on_change={:title} />
        <Hob.UI.button id="save" label="Save" on_click={{:save, 1}} />
        <Hob.UI.button id="off" label="Off" disabled={true} on_click={:off} />
        <div id="named" on_click="named"><text>Named</text></div>
        <div id="wrong" on_click={:mistyped}><text>Wrong</text></div>
        <div id="raise" on_click={:raise}><text>Raise</text></div>
        <div id="odd" on_click={:odd}><text>Odd</text></div>
        <div id="find" on_click={:find}><text>Find</text></div>
        <div id="other" on_click={:other}><text>Other</text></div>
        <div id="leave" on_click={:leave}><text>Leave</text></div>
      </div>
      """
    end

    @impl Hob.Window
    def menus(_assigns) do
      [
        {"Note", [item("Clear", :clear), submenu("More", [item("Sort", :sort)])]},
        {"Off", [item("Not now", :not_now, disabled: true)]}
      ]
    end

    @impl Hob.Window
    def handle_info({:change, :title, title}, socket),
      do: {:noreply, Socket.assign(socket, :title, title)}

    def handle_info({:click, {:save, n}, info}, socket),
      do: {:noreply, Socket.assign(socket, saved: n, info: info)}

    def handle_info({:click, "named", _info}, socket),
      do: {:noreply, Socket.assign(socket, :saved, :named)}

    def handle_info({:click, :clear, _info}, socket),
      do: {:noreply, Socket.assign(socket, :title, "")}

    def handle_info({:click, :sort, _info}, socket),
      do: {:noreply, Socket.assign(socket, :saved, :sorted)}

    def handle_info({:click, :raise, _info}, _socket), do: raise(ArgumentError, "no such note")
    def handle_info({:click, :odd, _info}, socket), do: {:ok, socket}

    def handle_info({:click, :find, _info}, socket) do
      find = socket.assigns.find
      {:noreply, Socket.start_async(socket, :find, fn -> find.() end)}
    end

    def handle_info({:click, :other, _info}, socket),
      do: {:noreply, Socket.open_window(socket, :other, __MODULE__, socket.assigns.other)}

    def handle_info({:click, :leave, _info}, socket),
      do: {:noreply, Socket.close_window(socket)}

    def handle_info({:note, title}, socket), do: {:noreply, Socket.assign(socket, :title, title)}

    @impl Hob.Window
    def handle_async(:find, {:ok, found}, socket),
      do: {:noreply, Socket.assign(socket, :found, found)}

    @impl Hob.Window
    def handle_close(%{assigns: %{title: ""}} = socket), do: {:close, socket}
    def handle_close(socket), do: {:stay, socket}
  end

  defmodule Heard do
    @moduledoc false
    use Hob.Window

    @impl Hob.Window
    def mount(_args, _session, socket), do: {:ok, Socket.assign(socket, :heard, nil)}

    @impl Hob.Window
    def render(_assigns) do
      ~HOB"""
      <div>
        <div id="row" on_click={{:pick, 1}} on_drop={{:drop, 1}}><text>Milk</text></div>
        <Hob.UI.input id="name" label="Name" value="" on_change={{:name, 1}} on_submit={{:add, 1}} />
      </div>
      """
    end

    @impl Hob.Window
    def handle_info(message, socket), do: {:noreply, Socket.assign(socket, :heard, message)}
  end

  defmodule Library do
    @moduledoc "Has a dialog to confirm with, and a menu. `forgets` is an app that never opens the dialog."
    use Hob.Window

    @impl Hob.Window
    def mount(args, _session, socket) do
      defaults = %{asking: false, menu: false, notes: 3, copied: nil, forgets: false}
      {:ok, Socket.assign(socket, Map.merge(defaults, args))}
    end

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div>
        <text>Notes: {@notes}</text>
        <Hob.UI.button id="ask" label="Delete" on_click={:ask} />
        <Hob.UI.Overlay.dialog id="sure" title="Really delete?" open={@asking} on_change={:asking} on_confirm={:delete}>
          <:content>
            <text>It can't be undone</text>
            <Hob.UI.button id="yes" label="Yes" on_click={:delete} />
          </:content>
        </Hob.UI.Overlay.dialog>
        <Hob.UI.Overlay.dropdown_menu id="edit" label="Edit" open={@menu} on_change={:menu} on_select={:chosen}>
          <:trigger><text>Edit</text></:trigger>
          <:item value="copy">Copy</:item>
          <:item value="cut" disabled={true}>Cut</:item>
        </Hob.UI.Overlay.dropdown_menu>
      </div>
      """
    end

    @impl Hob.Window
    def handle_info({:click, :ask, _info}, socket),
      do: {:noreply, Socket.assign(socket, :asking, not socket.assigns.forgets)}

    def handle_info({kind, :delete, _info}, socket) when kind in [:click, :confirm],
      do: {:noreply, Socket.assign(socket, notes: 0, asking: false)}

    def handle_info({:change, which, open?}, socket),
      do: {:noreply, Socket.assign(socket, which, open?)}

    def handle_info({:select, :chosen, what}, socket),
      do: {:noreply, Socket.assign(socket, :copied, {what, socket.assigns.menu})}

    def handle_info({:sleep, ms}, socket) do
      Process.sleep(ms)
      {:noreply, socket}
    end

    @impl Hob.Window
    def terminate(_reason, %{assigns: %{notes: 0}}), do: raise("notes not saved")
    def terminate(_reason, _socket), do: :ok
  end

  defmodule Hidden do
    @moduledoc false
    use Hob.Window

    @impl Hob.Window
    def mount(_args, _session, socket), do: {:ok, Socket.assign(socket, :heard, nil)}

    @impl Hob.Window
    def render(_assigns) do
      ~HOB"""
      <div>
        <div id="row" class="hidden" drag_id="a" on_drag_start={:row} on_drag_end={:row}></div>
        <div class="hidden"><text_input id="field" value="" on_change={:text} on_blur={:field} /></div>
      </div>
      """
    end

    @impl Hob.Window
    def handle_info(message, socket), do: {:noreply, Socket.assign(socket, :heard, message)}
  end

  # `Hob.Test` has functions with these names, for a native UI. They would clash.
  defp press(window, tag), do: click(window, tag)
  defp type(window, text), do: change(window, :title, text)

  describe "looking" do
    test "shows the assigns, the tree as it was written and its words" do
      window = open_window!(Notes, %{title: "Milk"}, session: %{user: "Ada"})

      assert %{title: "Milk", user: "Ada"} = assigns(window)
      assert %{type: :ui_button, attrs: %{id: "save"}} = find!(tree(window), on_click: {:save, 1})
      assert find!(tree(window), on_click: "named").attrs.id == "named"
      assert find!(tree(window), on_change: :title).attrs.value == "Milk"
      assert text(window) =~ "Title: Milk Name Save"
      assert window |> tree() |> find!(id: "title") |> text() == "Title: Milk"
    end

    test "mount/3 and render/1 raise in the test" do
      assert_raise ArgumentError, "no file", fn ->
        open_window!(Notes, %{fail: fn -> raise ArgumentError, "no file" end})
      end

      assert_raise RuntimeError, "no picture", fn ->
        open_window!(Notes, %{title: "unshowable"})
      end

      assert_raise RuntimeError, ~r/did not open: :no_file/, fn ->
        open_window!(Notes, %{fail: fn -> {:error, :no_file} end})
      end
    end

    test "a handle still works after the window's process died" do
      window = open_window!(Notes, %{title: "Milk"})
      change(window, :title, "Bread")
      pid = Windows.whereis(window.windows, :main)
      monitor = Process.monitor(pid)
      Process.exit(pid, :kill)
      assert_receive {:DOWN, ^monitor, :process, ^pid, :killed}

      assert assigns(window).title == "Milk"
      assert window |> change(:title, "Eggs") |> assigns() |> Map.fetch!(:title) == "Eggs"
      refute Windows.whereis(window.windows, :main) == pid
    end
  end

  describe "acting" do
    test "a click and a change arrive as they do from the native side" do
      window = open_window!(Notes)

      assert window
             |> change(:title, "Bread")
             |> click({:save, 1}, modifiers: [:shift])
             |> assigns()
             |> Map.take([:title, :saved, :info]) ==
               %{title: "Bread", saved: 1, info: %{modifiers: [:shift]}}

      assert window |> click("named") |> assigns() |> Map.fetch!(:saved) == :named
      save = find!(tree(window), id: "save")
      assert window |> click(save) |> assigns() |> Map.fetch!(:saved) == 1
      event = {:click, "named", %{modifiers: []}}
      assert window |> dispatch(event) |> assigns() |> Map.fetch!(:saved) == :named
    end

    test "a window hears the whole message, with the tag as the template has it" do
      window = open_window!(Heard)
      row = find!(tree(window), on_drop: {:drop, 1})
      name = find!(tree(window), id: "name")
      heard = fn window -> assigns(window).heard end

      assert window |> click({:pick, 1}) |> heard.() == {:click, {:pick, 1}, %{modifiers: []}}
      assert window |> click(row) |> heard.() == {:click, {:pick, 1}, %{modifiers: []}}
      assert window |> change({:name, 1}, "a") |> heard.() == {:change, {:name, 1}, "a"}
      assert window |> change(name, "b") |> heard.() == {:change, {:name, 1}, "b"}

      for event <- [{:drop, {:drop, 1}, %{drag_id: "a", side: :after}}, {:submit, {:add, 1}, "c"}],
          do: assert(window |> dispatch(event) |> heard.() == event)
    end

    test "a test without a native UI can have a press/2 and a type/2 of its own" do
      window = open_window!(Notes)
      assert window |> type("Milk") |> press({:save, 1}) |> assigns() |> Map.fetch!(:saved) == 1
    end

    test "what a closed dialog holds can't be read or clicked" do
      window = open_window!(Library, %{forgets: true})
      click(window, :ask)
      refute text(window) =~ "Really delete?"
      refute text(window) =~ "undone"

      for click <- [
            fn -> click(window, :delete) end,
            fn -> click(window, find!(tree(window), id: "yes")) end
          ],
          do: assert_raise(ArgumentError, ~r/the ui_dialog "sure" is closed/, click)

      assert_raise ArgumentError, ~r/can't send :confirm: the ui_dialog "sure" is closed/, fn ->
        dispatch(window, {:confirm, :delete, %{}})
      end

      assert assigns(window).notes == 3
    end

    test "what an open dialog holds can be" do
      window = open_window!(Library)
      assert window |> click(:ask) |> text() =~ "Really delete? It can't be undone Yes"

      assert window |> click(:delete) |> assigns() |> Map.take([:notes, :asking]) == %{
               notes: 0,
               asking: false
             }
    end

    test "a menu closes before it says what was chosen, as a real one" do
      window = open_window!(Library)
      refute text(window) =~ "Copy"
      choose = &dispatch(window, {:select, :chosen, &1})

      assert_raise ArgumentError, ~r/the ui_dropdown_menu "edit" is closed/, fn ->
        choose.("copy")
      end

      change(window, :menu, true)
      assert text(window) =~ "Copy Cut"

      assert_raise ArgumentError, ~r/sends one of \["copy"\], and not "cut"/, fn ->
        choose.("cut")
      end

      assert assigns(choose.("copy")).copied == {"copy", false}
    end

    test "the end of a drag and the loss of the focus arrive when the element is gone from the screen" do
      window = open_window!(Hidden)

      for event <- [{:drag_end, :row, %{drag_id: "a"}}, {:blur, :field, %{}}],
          do: assert(window |> dispatch(event) |> assigns() |> Map.fetch!(:heard) == event)

      assert_raise ArgumentError, ~r/can't be reached: the div "row" is hidden/, fn ->
        dispatch(window, {:drag_start, :row, %{drag_id: "a"}})
      end
    end

    test "terminate/2 that raises fails the test" do
      window = open_window!(Library, %{notes: 0})
      assert_raise RuntimeError, "notes not saved", fn -> close_window(window) end
    end

    test "a callback that takes too long is named, with its event" do
      window = open_window!(Library)

      assert_raise RuntimeError,
                   ~r/window :main hasn't come back from the message {:sleep, 6000}/,
                   fn ->
                     send_view(window, {:sleep, 6_000})
                   end
    end

    test "a menu item is clicked by its tag" do
      window = open_window!(Notes, %{title: "Milk"})
      assert window |> click(:clear) |> assigns() |> Map.fetch!(:title) == ""
      assert window |> click(:sort) |> assigns() |> Map.fetch!(:saved) == :sorted
      assert_raise ArgumentError, ~r/disabled/, fn -> click(window, :not_now) end
    end

    test "what nobody could do is refused by name" do
      window = open_window!(Notes)

      assert_raise ArgumentError, ~r/has on_click={:sav}; there is: .*{:save, 1}/, fn ->
        click(window, :sav)
      end

      assert_raise ArgumentError, ~r/on_click={:off} in window :main is disabled/, fn ->
        click(window, :off)
      end

      assert_raise ArgumentError, ~r/has on_change={{:save, 1}}/, fn ->
        change(window, {:save, 1}, "x")
      end

      assert_raise ArgumentError, ~r/the text has no on_click/, fn ->
        click(window, find!(tree(window), id: "title"))
      end

      assert_raise ArgumentError, ~r/hears of no :sneeze; it has on_click/, fn ->
        dispatch(window, {:sneeze, :a, 1})
      end
    end

    test "a message reaches the window's process" do
      window = open_window!(Notes)
      assert window |> send_view({:note, "Milk"}) |> assigns() |> Map.fetch!(:title) == "Milk"
      assert_raise FunctionClauseError, fn -> send_view(window, :unknown) end
    end

    test "a failing callback fails the test, and the window keeps its state" do
      window = open_window!(Notes, %{title: "Milk"})

      assert_raise ArgumentError, "no such note", fn -> click(window, :raise) end

      assert_raise RuntimeError, ~r/no handle_info\/2 clause for {:click, :mistyped/, fn ->
        click(window, :mistyped)
      end

      assert_raise RuntimeError, ~r/handle_info\/2 of window :main returned {:ok, /, fn ->
        click(window, :odd)
      end

      assert_raise RuntimeError, "no picture", fn -> change(window, :title, "unshowable") end
      assert assigns(window).title == "Milk"
    end
  end

  describe "waiting" do
    test "for a task the window started" do
      test = self()

      find = fn ->
        send(test, {:finding, self()})
        receive do: ({:found, what} -> what)
      end

      window = open_window!(Notes, %{find: find})
      click(window, :find)
      assert_receive {:finding, task}
      assert assigns(window).found == nil

      assert_raise ExUnit.AssertionError, ~r/its tasks didn't end within 0 ms/, fn ->
        await_async(window, 0)
      end

      send(task, {:found, 3})
      assert window |> await_async(30_000) |> assigns() |> Map.fetch!(:found) == 3
    end

    test "for what another process sends" do
      window = open_window!(Notes)
      pid = Windows.whereis(window.windows, :main)

      spawn(fn ->
        for title <- ["a", "b", "c"], do: send(pid, {:note, title})
      end)

      assert await_window(window, &(&1.title == "c"), 30_000) == window

      assert_raise ExUnit.AssertionError, ~r/within 1 ms.*title: "c"/s, fn ->
        await_window(window, &(&1.title == "d"), 1)
      end
    end
  end

  describe "several windows" do
    test "one that the app opened is found by its name" do
      window = open_window!(Notes, %{title: "Milk", other: %{title: "Bread"}})
      other = window |> click(:other) |> window!(:other)

      change(other, :title, "Eggs")
      assert assigns(other).title == "Eggs"
      assert assigns(window).title == "Milk"

      assert_raise ArgumentError, ~r/no window :none is open; open: :main, :other/, fn ->
        window!(window, :none)
      end
    end

    test "one that fails to open says why" do
      window = open_window!(Notes, %{other: %{fail: fn -> raise "no other" end}})
      # The click doesn't wait for the other window, and says it if that has failed by then.
      assert_raise RuntimeError, "no other", fn -> window |> click(:other) |> window!(:other) end
    end

    test "one is opened beside another, under a name of its own" do
      window = open_window!(Notes, %{}, session: %{user: "Ada"})
      other = open_window!(Notes, %{title: "Bread"}, in: window, name: "second", title: "Second")
      assert %{user: "Ada", title: "Bread"} = assigns(other)

      assert_raise ArgumentError, ~r/:main is open already/, fn ->
        open_window!(Notes, %{}, in: window)
      end

      assert_raise ArgumentError, ~r/:session can only be given with the first/, fn ->
        open_window!(Notes, %{}, in: window, name: :third, session: %{})
      end
    end

    test "an app's own Hob.Windows takes the native side of the tests" do
      windows = start_supervised!({Windows, native: Hob.Test.Native})
      {:ok, _id, _pid} = Windows.open(windows, :main, Notes, %{title: "Milk"})
      assert windows |> window!(:main) |> assigns() |> Map.fetch!(:title) == "Milk"

      assert_raise ArgumentError, ~r/no Hob.Windows started with/, fn ->
        window!(self(), :main)
      end
    end

    test "the last one opened has the focus, and the one before it once that closes" do
      window = open_window!(Notes)
      other = open_window!(Notes, %{}, in: window, name: :other)

      focused = fn ->
        for %{focused: true, name: name} <- Windows.list(window.windows), do: name
      end

      assert focused.() == [:other]
      assert close_window(other) == :closed
      assert focused.() == [:main]
    end
  end

  describe "closing" do
    test "asks handle_close/1" do
      window = open_window!(Notes, %{title: "not saved"})
      assert close_window(window) == :open
      change(window, :title, "")
      assert close_window(window) == :closed
      assert_raise ArgumentError, "window :main is closed", fn -> assigns(window) end
      assert_raise ArgumentError, "window :main is closed", fn -> close_window(window) end
    end

    test "a window may close itself" do
      window = open_window!(Notes)
      assert %Window{} = click(window, :leave)
      assert_raise ArgumentError, "window :main is closed", fn -> assigns(window) end
    end
  end

  defmodule Keys do
    @moduledoc false
    use Hob.Window

    import Hob.Menu, only: [item: 3]

    @impl Hob.Window
    def mount(args, _session, socket),
      do:
        {:ok,
         Socket.assign(
           socket,
           Map.merge(%{asking: false, done: [], field: "name", stay: false}, args)
         )}

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div>
        <Hob.UI.input id={@field} label="Name" value="" on_change={:name} />
        <Hob.UI.input id="off" label="Off" value="" disabled={true} on_change={:off} />
        <Hob.UI.Overlay.dialog id="ask" open={@asking} title="Really delete?" on_change={:asking}>
          <:content><Hob.UI.input id="why" label="Why" value="" on_change={:why} /></:content>
        </Hob.UI.Overlay.dialog>
      </div>
      """
    end

    @impl Hob.Window
    def menus(assigns) do
      [
        {"File",
         [
           item("Save", :save, key: "primary-s", disabled: assigns.stay == true),
           item("Yes", :yes, in_dialog: true)
         ]}
      ]
    end

    @impl Hob.Window
    def shortcuts(_assigns), do: [{"delete", :trash}, {"y", {:sure, 1}, in_dialog: true}]

    @impl Hob.Window
    def handle_info({:change, :asking, asking}, socket),
      do: {:noreply, Socket.assign(socket, :asking, asking)}

    def handle_info({:run, fun}, socket), do: {:noreply, fun.(socket)}

    def handle_info({kind, tag, answer}, socket) when kind in [:open_files, :save_file],
      do: {:noreply, Socket.update(socket, :done, &(&1 ++ [{kind, tag, answer}]))}

    def handle_info({:focus, id}, socket), do: {:noreply, Socket.focus(socket, id)}

    def handle_info({:click, tag, _info}, socket),
      do: {:noreply, Socket.update(socket, :done, &(&1 ++ [tag]))}

    @impl Hob.Window
    def handle_close(%{assigns: %{stay: stuck}}) when is_function(stuck), do: stuck.()
    def handle_close(socket), do: {if(socket.assigns.stay, do: :stay, else: :close), socket}
  end

  describe "shortcuts, focus and quitting" do
    test "a shortcut is pressed by its key or clicked by its tag" do
      window = open_window!(Keys)
      window |> press_shortcut("primary-s") |> press_shortcut("delete") |> click({:sure, 1})
      assert assigns(window).done == [:save, :trash, {:sure, 1}]

      assert_raise ArgumentError, ~r/has the shortcut "f9" now; there is: "primary-s"/, fn ->
        press_shortcut(window, "f9")
      end

      assert_raise ArgumentError, fn -> press_shortcut(window, "Ctrl+S") end
      stays = open_window!(Keys, %{stay: true})

      assert_raise ArgumentError, ~r/"primary-s" now/, fn ->
        press_shortcut(stays, "primary-s")
      end
    end

    test "behind a dialog the page rests" do
      window = open_window!(Keys, %{asking: true})
      window |> press_shortcut("y") |> click(:yes)

      for key <- ["primary-s", "delete"],
          do: assert_raise(ArgumentError, fn -> press_shortcut(window, key) end)

      assert_raise ArgumentError, ~r/is disabled/, fn -> click(window, :save) end
      assert_raise ArgumentError, fn -> click(window, :trash) end
      assert assigns(window).done == [{:sure, 1}, :yes]
      window |> change(:asking, false) |> press_shortcut("delete")
      assert List.last(assigns(window).done) == :trash
    end

    test "an element with a file's name as its id gets the focus too" do
      name = <<"caf", 233, ".jpg">>
      window = open_window!(Keys, %{field: name})
      assert window |> send_view({:focus, name}) |> focused() == name
    end

    test "the focus is where the window put it, if that is on the screen" do
      window = open_window!(Keys)
      assert focused(window) == nil
      assert window |> send_view({:focus, "name"}) |> focused() == "name"
      # It stays there.
      assert window |> send_view({:focus, "off"}) |> focused() == "name"
      assert window |> send_view({:focus, "why"}) |> focused() == nil
    end

    test "dialogs for files are answered by their tag, in any order" do
      asks = fn socket ->
        socket |> Socket.open_files(:one) |> Socket.open_files({:many, 1}, multiple: true)
      end

      window = Keys |> open_window!() |> send_view({:run, asks})
      paths = ["/a", <<"/", 255>>]

      assert_raise ArgumentError, ~r/and one unless/, fn ->
        answer_dialog(window, :one, {:ok, paths})
      end

      assert_raise ArgumentError, ~r/and one unless/, fn ->
        answer_dialog(window, :one, {:ok, []})
      end

      assert_raise ArgumentError, ~r/full path/, fn ->
        answer_dialog(window, :one, {:ok, ["a"]})
      end

      window |> answer_dialog({:many, 1}, {:ok, paths}) |> answer_dialog(:one, :cancelled)
      answers = [{:open_files, {:many, 1}, {:ok, paths}}, {:open_files, :one, :cancelled}]
      assert assigns(window).done == answers
      assert_raise ArgumentError, ~r/no dialog/, fn -> answer_dialog(window, :one, :cancelled) end
    end

    test "what screen readers were given" do
      says = &(&1 |> Socket.announce("Saved") |> Socket.announce("Full", :assertive))
      window = Keys |> open_window!() |> send_view({:run, says})
      # What can't wait is said first.
      assert announced(window) == ["Full", "Saved"]
    end

    test "every window is asked to quit" do
      test = self()
      window = open_window!(Keys, %{}, on_quit: fn -> send(test, :stopped) end)
      stays = open_window!(Keys, %{stay: true}, in: window, name: :stays)
      assert quit_app(window) == :open
      assert assigns(window).done == []
      refute_received :stopped

      assert click(stays, :yes) == stays
      :ok = Windows.close(window.windows, :stays, force: true)
      assert quit_app(window) == :quit
      assert_received :stopped
      assert Windows.list(window.windows) == []
      # Without a function of the test's too.
      assert quit_app(open_window!(Keys)) == :quit
    end

    test "a window that gives no answer keeps the app from the user, and not from the system" do
      test = self()
      stuck = fn -> send(test, :asked) && Process.sleep(:infinity) end

      for {by, outcome} <- [user: :open, system: :quit] do
        window = open_window!(Keys, %{stay: stuck})
        assert quit_app(window, by: by) == outcome
        assert_received :asked
      end

      window = open_window!(Keys)
      assert_raise ArgumentError, fn -> quit_app(window, by: :me) end
    end
  end

  defp one_line, do: filter(string(:printable), &(not (&1 =~ ~r/[\n\r]/)))

  property "a window ends where its last change put it, whatever its other windows do" do
    window = open_window!(Notes)
    other = open_window!(Notes, %{}, in: window, name: :other)

    check all(changes <- list_of({boolean(), one_line()}, min_length: 1)) do
      for {here?, title} <- changes,
          do: change(if(here?, do: window, else: other), :title, title)

      for {here?, window} <- [{true, window}, {false, other}],
          {_here?, title} <- changes |> Enum.filter(&(elem(&1, 0) == here?)) |> Enum.take(-1) do
        assert assigns(window).title == title
      end
    end
  end
end

defmodule Hob.Test.WindowExceptTest do
  use Hob.Test, async: true, except: [text: 1, find!: 2]

  # It compiles: neither of these is imported.
  defp text(id), do: "my own #{id}"
  defp find!(tree, id), do: Hob.Tree.find!(tree, id: id)

  test "a helper can be left out for one of the test's own" do
    window = open_window!(Hob.Test.WindowTest.Library)
    assert %{attrs: %{label: "Delete"}} = find!(tree(window), "ask")
    assert text("ask") == "my own ask"
  end
end
