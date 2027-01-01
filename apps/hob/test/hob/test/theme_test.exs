defmodule Hob.Test.ThemeTest do
  use Hob.Test, async: true

  alias Hob.Windows

  defmodule Card do
    @moduledoc false
    use Hob.Window

    @impl Hob.Window
    def mount(_args, _session, socket), do: {:ok, Hob.Socket.assign(socket, :told, [])}

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div id="card" class="bg-card hover:bg-muted">
        <text id="note" class="text-muted-foreground/50">{inspect(@told)}</text>
        <div id="plain" class="bg-white" />
      </div>
      """
    end

    @impl Hob.Window
    def handle_info({:window, :appearance, appearance}, socket),
      do: {:noreply, Hob.Socket.assign(socket, :told, [appearance | socket.assigns.told])}
  end

  test "the system is light until the test says otherwise, and the windows are told" do
    window = open_window!(Card)
    beside = open_window!(Card, %{}, in: window, name: :beside)
    assert appearance(window) == :light
    assert find!(tree(window), id: "card").attrs.colors == %{background: "card #ffffff"}

    assert window |> system_appearance(:dark) |> appearance() == :dark
    assert assigns(window).told == [:dark]
    assert assigns(beside).told == [:dark]

    tree = tree(window)
    assert find!(tree, id: "card").attrs.colors == %{background: "card #0a0a0a"}
    assert find!(tree, id: "note").attrs.colors == %{color: "muted-foreground/50 #a3a3a380"}
    refute Map.has_key?(find!(tree, id: "plain").attrs, :colors)

    system_appearance(window, :dark)
    assert assigns(window).told == [:dark]

    late = open_window!(Card, %{}, in: window, name: :late)
    assert assigns(late).told == [:dark]
  end

  defmodule Both do
    @moduledoc false
    use Hob.Window

    @impl Hob.Window
    def render(assigns) do
      assigns = Map.put_new(assigns, :wide, "w-10 dark:w-20")

      ~HOB"""
      <div id="both" class="bg-white dark:bg-card" style={[opacity: 0.5]}>
        <text class="dark:hidden">Day</text>
        <text class="hidden dark:block">Night</text>
        <div id="wide" class={@wide} style={%{height: 3}} />
      </div>
      """
    end
  end

  defmodule Handed do
    @moduledoc false
    use Hob.Window

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div>
        <.card id="text" class="p-4 dark:bg-slate-900 dark:p-2" />
        <.card id="list" class={["p-4", "dark:bg-slate-900", "dark:p-2"]} />
      </div>
      """
    end

    defp card(assigns), do: ~HOB(<div id={@id} class={["bg-white", @class]} />)
  end

  test "dark: works through a component of the app that hands its class on" do
    window = open_window!(Handed)
    slate = [:rgb, 0x0F172A]

    for {mode, color, padding} <- [{:light, [:rgb, 0xFFFFFF], 16.0}, {:dark, slate, 8.0}] do
      system_appearance(window, mode)

      for id <- ["text", "list"] do
        style = find!(tree(window), id: id).attrs.style
        assert {mode, style[:background], style[:padding]} == {mode, color, [:px, padding]}
      end
    end
  end

  test "the tree is the one of the mode, with what style= says in both" do
    window = open_window!(Both)
    assert text(window) == "Day"
    both = find!(tree(window), id: "both")

    assert [width: :full, height: :full] ++ [background: [:rgb, 0xFFFFFF], opacity: 0.5] ==
             both.attrs.style

    refute Map.has_key?(both.attrs, :colors)

    system_appearance(window, :dark)
    assert text(window) == "Night"
    tree = tree(window)
    both = find!(tree, id: "both")

    assert [width: :full, height: :full] ++ [background: [:theme, :card, 100], opacity: 0.5] ==
             both.attrs.style

    assert both.attrs.colors == %{background: "card #0a0a0a"}
    assert find!(tree, id: "wide").attrs.style == [width: [:px, 80.0], height: 3]
  end

  test "a fixed app stays as it is, and its windows hear nothing of the system" do
    window = open_window!(Card)
    :ok = Windows.set_appearance(window.windows, :light)
    system_appearance(window, :dark)
    assert appearance(window) == :light
    assert assigns(window).told == []

    :ok = Windows.set_appearance(window.windows, :system)
    assert appearance(window) == :dark
    assert assigns(window).told == [:dark]
  end
end
