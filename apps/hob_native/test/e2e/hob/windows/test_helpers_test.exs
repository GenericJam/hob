Code.require_file("../../../support/desktop/things_to_click.exs", __DIR__)

defmodule Hob.Windows.TestHelpersE2ETest do
  @moduledoc """
  Holds `Hob.Test`, which has no screen, to a window that is on one: the same window hears the same of
  both, and what `Hob.Test` calls shut isn't drawn.
  """
  use Hob.TestSupport.Desktop.WindowCase, async: false

  alias Hob.Event.Value
  alias Hob.Inspector
  alias Hob.Socket
  alias Hob.Test
  alias Hob.TestSupport.ThingsToClick, as: Things
  alias Hob.Window.Shown
  alias Hob.Windows

  defmodule Everything do
    @moduledoc "Keeps the messages it heard, newest first, and shows what they changed."
    use Hob.Window

    @impl Hob.Window
    def mount(args, _session, socket) do
      defaults = %{
        heard: [],
        text: "",
        key: "",
        on: false,
        language: "rust",
        volume: 5.0,
        row: nil,
        open: [],
        popover: false,
        dialog: false,
        menu: false
      }

      {:ok, Socket.assign(socket, Map.merge(defaults, args))}
    end

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div class="flex flex-col w-full h-full gap-1 p-2 bg-white text-black">
        <Hob.UI.button id="save" label="Save" on_click={:save} />
        <Hob.UI.input id="text" label="Text" value={@text} on_change={:text} on_submit={:submitted} />
        <text_input id="key" class="w-full h-6" value={@key} on_change={:key} on_keydown={:down} on_keyup={:up} />
        <Hob.UI.checkbox id="on" label="On" checked={@on} on_change={:on} />
        <Hob.UI.select id="language" label="Language" value={@language} options={[{"Rust", "rust"}, {"Zig", "zig"}]} on_change={:language} />
        <Hob.UI.slider id="volume" label="Volume" value={@volume} min={0} max={10} on_change={:volume} on_release={:released} />
        <div id="pad" class="w-20 h-6 bg-red-500" on_pointer={:pad} />
        <div id="first" class="w-20 h-6" drag_id="one" on_drag_start={:lifted} on_drag_end={:let_go}><text>One</text></div>
        <div id="second" class="w-20 h-6" on_drop={:dropped}><text>Two</text></div>
        <Hob.UI.virtual_list id="rows" label="Rows" item_height={24} class="h-[60px] shrink-0" selected={@row} on_change={:row} on_activate={:opened}>
          <Hob.UI.virtual_list_item id="a"><text>A</text></Hob.UI.virtual_list_item>
          <Hob.UI.virtual_list_item id="b"><text>B</text></Hob.UI.virtual_list_item>
        </Hob.UI.virtual_list>
        <Hob.UI.accordion id="parts" expanded={@open} on_change={:open}>
          <Hob.UI.accordion_item id="part" title="Part"><text id="in-part">Inside</text></Hob.UI.accordion_item>
        </Hob.UI.accordion>
        <Hob.UI.Overlay.popover id="more" label="More" open={@popover} on_change={:popover}>
          <:trigger><text>More</text></:trigger>
          <:content><text id="in-popover">Inside</text></:content>
        </Hob.UI.Overlay.popover>
        <Hob.UI.Overlay.dropdown_menu id="edit" label="Edit" open={@menu} on_change={:menu} on_select={:chosen}>
          <:trigger><text>Edit</text></:trigger>
          <:item value="copy">Copy</:item>
        </Hob.UI.Overlay.dropdown_menu>
        <Hob.UI.Overlay.dialog id="sure" title="Sure?" open={@dialog} on_change={:dialog} on_confirm={:sure}>
          <:content><text id="in-dialog">Inside</text></:content>
        </Hob.UI.Overlay.dialog>
        <div class="hidden"><text id="in-hidden">Inside</text></div>
      </div>
      """
    end

    @impl Hob.Window
    def handle_info({kind, tag, value} = message, socket) do
      socket = Socket.update(socket, :heard, &[message | &1])

      if kind == :change and is_map_key(socket.assigns, tag),
        do: {:noreply, Socket.assign(socket, tag, value)},
        else: {:noreply, socket}
    end
  end

  setup %{windows: app} do
    {:ok, _id, _pid} =
      Windows.open(app, :all, Everything, %{}, title: "Everything", size: {500, 760})

    %{app: app}
  end

  # What the window on the screen heard of `fun`, oldest first.
  defp real(app, fun) do
    before = length(Inspector.assigns(app).heard)
    fun.()
    Inspector.settle(app)
    app |> Inspector.assigns() |> Map.fetch!(:heard) |> Enum.reverse() |> Enum.drop(before)
  end

  defp tested(args \\ %{}, fun) do
    window = Test.open_window!(Everything, args)
    fun.(window)
    Enum.reverse(Test.assigns(window).heard)
  end

  test "what a person does arrives as the helpers send it", %{app: app} do
    assert real(app, fn -> Inspector.click(app, "save", modifiers: ["shift", "primary"]) end) ==
             tested(&Test.click(&1, :save, modifiers: [:shift, :primary]))

    typed =
      real(app, fn ->
        Inspector.type(app, "a", into: "text")
        Inspector.press(app, "enter")
      end)

    assert typed == tested(&(&1 |> Test.change(:text, "a") |> Test.submit(:submitted, "a")))

    assert real(app, fn -> Inspector.check(app, "on") end) == tested(&Test.change(&1, :on, true))

    assert real(app, fn -> Inspector.select_option(app, "language", "Zig") end) ==
             tested(&Test.select(&1, :language, "zig"))

    chosen =
      real(app, fn ->
        Inspector.click(app, text: "Edit")
        Inspector.click(app, role: "menuitem", name: "Copy")
      end)

    assert chosen ==
             tested(
               &(&1
                 |> Test.change(:menu, true)
                 |> Test.dispatch({:select, :chosen, "copy"}))
             )

    assert chosen == [{:change, :menu, true}, {:change, :menu, false}, {:select, :chosen, "copy"}]

    opened = real(app, fn -> Inspector.dblclick(app, text: "B") end)
    assert List.last(opened) == {:activate, :opened, "b"}

    assert opened |> Enum.uniq() ==
             tested(&(&1 |> Test.change(:row, "b") |> Test.activate(:opened, "b")))
  end

  test "whatever a window hears, a test can send, and it arrives unchanged", %{app: app} do
    heard =
      real(app, fn ->
        Inspector.focus(app, "key")
        Inspector.press(app, "k")
        Inspector.click(app, "pad")
        Inspector.click(app, test_id: "volume", position: [60, 8])
        Inspector.drag(app, "first", "second")
        Inspector.click(app, text: "Part")
        Inspector.click(app, text: "More")
        Inspector.press(app, "escape")
      end)

    kinds = heard |> Enum.map(&elem(&1, 0)) |> Enum.uniq() |> Enum.sort()

    assert kinds == [:change, :drag_end, :drag_start, :drop, :keydown, :keyup, :pointer, :release]

    assert heard == tested(fn window -> Enum.each(heard, &Test.dispatch(window, &1)) end)

    for {kind, tag, value} <- heard do
      senders = Test.tree(Test.open_window!(Everything)) |> Shown.entries()
      %{element: element} = Enum.find(senders, &(&1.element.attrs[:"on_#{kind}"] == tag))
      # Whether a switch may take that value depends on how it is.
      unless is_boolean(value), do: assert(Value.check(kind, element, value) == {:ok, value})
    end

    {:pointer, :pad, down} = Enum.find(heard, &match?({:pointer, _, %{phase: :down}}, &1))

    assert tested(&Test.pointer(&1, :pad, :down, {down.x, down.y}, {down.width, down.height})) ==
             [{:pointer, :pad, down}]
  end

  # Each is a window, and what of it hears a real click has to be what a test can click, and what
  # the inspector says can be clicked. `os_a11y_atspi_e2e_test.exs` goes on to screen readers.
  test "what a real click reaches is what a test and an agent can click", %{app: app} do
    answers =
      for args <- Things.all() do
        {:ok, id, _pid} = Windows.open(app, args, Things, args, size: {500, 400})
        Inspector.settle(app, window: id)

        looked =
          for {tag, target} <- Things.targets(args), do: {tag, clicked(app, id, tag, target)}

        :ok = Windows.close(app, args)

        %{
          args: args,
          real: for({tag, %{heard?: true}} <- looked, do: tag),
          inspector: for({tag, %{seen?: true}} <- looked, do: tag),
          tested: for({tag, _target} <- Things.targets(args), clickable?(args, tag), do: tag)
        }
      end

    assert [%{args: %{around: nil}, real: [:button, :div, :checkbox, :in]} | _others] = answers
    assert for(%{real: real} = row <- answers, row.tested != real, do: row) == []
    assert for(%{real: real} = row <- answers, row.inspector != real, do: row) == []

    # It isn't empty because nothing was clicked, or everything.
    assert Enum.any?(answers, &(&1.real == []))
  end

  # Whether the element hears a real click, and whether the inspector says so before it.
  defp clicked(app, id, tag, target) do
    before = length(Inspector.assigns(app, window: id).heard)

    case place(app, id, tag, target) do
      nil ->
        %{heard?: false, seen?: false}

      {x, y} ->
        # A person's pointer is there before the click, which is what a hover style waits for.
        Inspector.hover(app, [x, y], window: id)
        Inspector.settle(app, window: id)
        [element] = Inspector.find(app, [test_id: target], window: id)
        :ok = click_at(id, x, y, [])
        Inspector.settle(app, window: id)
        heard = Inspector.assigns(app, window: id).heard

        %{
          heard?: tag in Enum.take(heard, length(heard) - before),
          seen?: element.visible and element.enabled
        }
    end
  end

  # Where to click. What isn't laid out has no place.
  defp place(app, id, tag, target) do
    elements = Inspector.layout(app, window: id).elements

    case Enum.find(elements, &(&1[:id] == target)) do
      # Below what is in the row.
      %{x: x, y: y, height: height} when tag == :row -> {x + 20, y + height - 10}
      %{x: x, y: y, width: width, height: height} -> {x + width / 2, y + height / 2}
      nil -> nil
    end
  end

  defp clickable?(args, tag) do
    window = Test.open_window!(Things, args)

    {kind, value} =
      case tag do
        :row -> {:change, "target-row"}
        :checkbox -> {:change, true}
        _button -> {:click, %{modifiers: []}}
      end

    Test.dispatch(window, {kind, tag, value})
    tag in Test.assigns(window).heard
  rescue
    ArgumentError -> false
  end

  test "what counts as shut in a test isn't on the screen, and what is open is", %{app: app} do
    hidden = ["in-part", "in-popover", "in-dialog", "in-hidden"]

    for {open, args} <- [
          {[], %{}},
          {["in-part"], %{open: ["part"]}},
          {["in-popover"], %{popover: true}},
          {["in-dialog"], %{dialog: true}}
        ] do
      {:ok, id, _pid} = Windows.open(app, args, Everything, args, size: {500, 760})
      Inspector.settle(app, window: id)
      drawn = for name <- hidden, Inspector.find(app, [test_id: name], window: id) != [], do: name

      window = Test.open_window!(Everything, args)

      shut =
        for %{element: element, shut: nil} <- Shown.entries(Test.tree(window)),
            do: element.attrs[:id]

      reachable = for name <- hidden, name in shut, do: name

      assert {args, drawn} == {args, open}
      assert {args, reachable} == {args, open}
      assert length(String.split(Test.text(window), "Inside")) == length(open) + 1
      :ok = Windows.close(app, args)
    end
  end
end
