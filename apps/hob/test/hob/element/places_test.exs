defmodule Hob.Element.PlacesTest do
  # By what an element that scrolls is known to the native side.
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog
  import Hob.Template, only: [sigil_HOB: 2]

  alias Hob.Element

  def page(assigns) do
    ~HOB"""
    <div>
      <text :if={@note}>Note</text>
      <div class="overflow-y-auto" />
      <div class={["p-2", @long && "overflow-auto"]} />
      <scroll />
      <div class="p-2" />
      <div id="named" class="overflow-y-auto" />
    </div>
    """
  end

  def list(assigns), do: ~HOB(<div class="overflow-y-auto">{@children}</div>)

  test "it is the same whatever comes before it, and whether it scrolls now" do
    seen = fn assigns ->
      for child <- Element.to_payload(page(assigns)).children, do: child.attrs[:__place__]
    end

    assert [one, two, three, nil, nil] = seen.(%{note: false, long: false})
    assert [nil, one, two, three, nil, nil] == seen.(%{note: true, long: true})
    assert length(Enum.uniq([one, two, three])) == 3
    # Nothing of the source is in it.
    assert one in 1..0xFFFFFFFF
  end

  test "it counts within the nearest id around it, without a word" do
    assigns = %{}

    tree = ~HOB"""
    <div>
      <div id="a"><div><.list /></div></div>
      <div id="b"><.list /></div>
      <div id="c"><.list><div id="d"><.list /></div></.list></div>
    </div>
    """

    {payload, log} = with_log(fn -> Element.to_payload(tree) end)
    assert length(Enum.uniq(places(payload))) == 4
    refute log =~ "scrolls"
  end

  test "twice in one of those they are numbered, and the log asks for ids once" do
    assigns = %{}
    tree = ~HOB(<div><div id="a"><.list /><.list /></div><.list /></div>)

    {payload, log} = with_log(fn -> Element.to_payload(tree) end)
    assert payload |> places() |> Enum.uniq() |> length() == 3

    assert log =~
             ~r/scrolls in Hob.Element.PlacesTest.list\/1, line \d+ is in the window several times, and has no id/

    refute capture_log(fn -> Element.to_payload(tree) end) =~ "scrolls"
  end

  def maybe(assigns),
    do: ~HOB(<div><div :for={long <- @long} class={["p-2", long && "overflow-y-auto"]} /></div>)

  test "it asks only when two of them scroll now, and each keeps its own place" do
    for long <- [[false, false], [true, false]] do
      {payload, log} = with_log(fn -> Element.to_payload(maybe(%{long: long})) end)
      refute log =~ "scrolls"
      assert payload |> places() |> Enum.uniq() |> length() == 2
    end

    assert capture_log(fn -> Element.to_payload(maybe(%{long: [true, true]})) end) =~
             "PlacesTest.maybe/1, line"
  end

  test "one that scrolls only in the dark has a place too" do
    assigns = %{}
    assert [_place] = places(Element.to_payload(~HOB(<div class="dark:overflow-y-auto" />)))
  end

  test "a class that only the caller knows leaves no place, and the log asks for an id" do
    assigns = %{class: "overflow-y-auto"}

    log =
      capture_log(fn ->
        assert places(Element.to_payload(~HOB(<item class={@class} />))) == []
      end)

    assert log =~ "a <item> that scrolls has no id, and its class isn't written in its template"

    named = ~HOB(<item id="a" class={@class} />)
    refute capture_log(fn -> Element.to_payload(named) end) =~ "scrolls"
  end

  defp places(%{attrs: attrs, children: children}),
    do: List.wrap(attrs[:__place__]) ++ Enum.flat_map(children, &places/1)

  defp places(_text), do: []
end
