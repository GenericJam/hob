defmodule Hob.Template.EventsTest do
  # Compiles modules, and reads what the compiler prints.
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  alias Hob.Element
  alias Hob.Window.Tree

  defmodule Dials do
    @moduledoc false
    @behaviour Hob.Template.Control

    import Hob.Template, only: [sigil_HOB: 2]

    alias Hob.Template.Control

    @impl true
    def __controls__ do
      %{
        dial: %Control{attributes: [:id, :on_change, :on_click], required: [:id, :on_change]},
        map: %Control{attributes: [:id, :"phx-zoom"], required: [:"phx-zoom"]}
      }
    end

    def map(assigns), do: ~HOB|<div id={assigns[:id]} />|
    def dial(assigns), do: ~HOB|<div id={@id} on_click={assigns[:on_click]} />|
  end

  test "a Hob.Window writes on_click, and a Hob.View phx-click" do
    for tag <- ["button", "Hob.Template.EventsTest.Dials.dial"] do
      change = if tag == "button", do: "", else: "on_change={:a}"

      assert compile("Hob.Window", ~s|<#{tag} id="a" phx-click="x" #{change} />|) ==
               "phx-click on a <#{tag}>: in a Hob.Window write on_click={...}. " <>
                 "It arrives as {:click, tag, info}. " <>
                 "A component for a Hob.View goes into a module of its own"

      assert compile("Hob.View", ~s|<#{tag} id="a" on_click={:x} />|) ==
               "on_click on a <#{tag}> is for a Hob.Window; in a Hob.View write phx-click=\"...\". " <>
                 "A component for a Hob.Window goes into a module of its own"

      assert :compiles == compile("Hob.Window", ~s|<#{tag} id="a" on_click={:x} #{change} />|)
    end

    assert :compiles == compile("Hob.View", ~s|<button id="a" phx-click="x" />|)
    assert compile("Hob.Window", ~s|<text_input phx-change="x" />|) =~ "{:change, tag, value}"
  end

  test "the names it lists are those that count there" do
    dial = &~s|<Hob.Template.EventsTest.Dials.dial id="a" #{&1} />|

    assert compile("Hob.Window", dial.("")) =~ ~r/needs on_change$/
    assert compile("Hob.View", dial.("")) =~ ~r/needs phx-change$/

    assert compile("Hob.Window", dial.("colour={1}")) =~
             "It has class, id, on_change, on_click, style"

    assert compile("Hob.View", dial.("colour={1}")) =~
             "It has class, id, phx-change, phx-click, style"

    refute compile("Hob.Window", ~s|<button wattage={1} />|) =~ "phx-"
  end

  test "a package's own name that only looks like an event is left alone" do
    map = &~s|<Hob.Template.EventsTest.Dials.map #{&1} />|

    for behaviour <- ["Hob.Window", "Hob.View", nil] do
      assert :compiles == compile(behaviour, map.(~s|phx-zoom="1"|))
      assert compile(behaviour, map.("")) =~ ~r/needs phx-zoom$/
    end
  end

  test "another module may be drawn by both, so there it is seen when it is drawn" do
    for event <- [~s|phx-click="x"|, "on_click={:x}"] do
      assert :compiles == compile(nil, ~s|<button id="a" #{event} />|)
    end

    assert_raise Element.RefusedError, ~r/in a Hob.Window write on_click/, fn ->
      Tree.encode(%Element{type: :button, attrs: ["phx-click": "x"]})
    end

    assert_raise ArgumentError, ~r/a Hob.View takes phx-click/, fn ->
      Element.to_payload(%Element{type: :button, attrs: [on_click: :x]})
    end
  end

  test "an attribute of one's own component may have any name" do
    for {behaviour, attribute} <- [
          {"Hob.Window", ~s|phx-click="x"|},
          {"Hob.View", ~s|on_click="x"|}
        ],
        do: assert(:compiles == compile(behaviour, "<.own #{attribute} />"))
  end

  # What the compiler says, in a module of a window, a view or neither.
  defp compile(behaviour, template) do
    code = """
    defmodule Hob.Template.EventsTest.Probe do
      #{if behaviour, do: "use #{behaviour}", else: "import Hob.Template, only: [sigil_HOB: 2]"}

      def render(assigns), do: ~HOB[#{template}]
      def own(assigns), do: ~HOB[<div>{inspect(assigns)}</div>]
      def mount(_args, state), do: {:ok, state}
    end
    """

    capture_io(:stderr, fn ->
      said =
        try do
          [{module, _code}] = Code.compile_string(code)
          :code.purge(module)
          :code.delete(module)
          :compiles
        rescue
          error in CompileError -> error.description
        end

      send(self(), {:said, said})
    end)

    receive do: ({:said, said} -> said)
  end
end
