defmodule Hob.Template.ComponentAttributesCards do
  @moduledoc false
  import Hob.Template, only: [sigil_HOB: 2]

  def imported(assigns),
    do: ~HOB(<div id={@id} class={["rounded-md", @class]}>{@children}</div>)

  def given(assigns), do: assigns
end

defmodule Hob.Template.ComponentAttributesTest do
  # What a template gives a function component arrives as it was written.
  use ExUnit.Case, async: true
  use ExUnitProperties

  import Hob.Template, only: [sigil_HOB: 2]

  alias Hob.Element

  alias Hob.Template.ComponentAttributesCards, as: Cards

  import Cards

  def local(assigns), do: ~HOB(<div id={@id} class={["rounded-md", @class]}>{@children}</div>)

  def titled(assigns) do
    ~HOB"""
    <div>
      <div :for={title <- @title} class={["font-bold", title.attrs[:class]]}>{title.children}</div>
    </div>
    """
  end

  test "a class is handed on to an element inside, however it is written" do
    assigns = %{class: "p-4 flex"}
    wanted = Element.to_payload(~HOB(<div id="a" class="rounded-md p-4 flex">A</div>))

    for card <- [
          ~HOB(<.local id="a" class="p-4 flex">A</.local>),
          ~HOB(<.local id="a" class={["p-4", nil, "flex"]}>A</.local>),
          ~HOB(<.local id="a" class={@class}>A</.local>),
          ~HOB(<.imported id="a" class="p-4 flex">A</.imported>),
          ~HOB(<.imported id="a" class={@class}>A</.imported>),
          ~HOB(<Cards.imported id="a" class="p-4 flex">A</Cards.imported>),
          ~HOB(<Cards.imported id="a" class={@class}>A</Cards.imported>)
        ],
        do: assert(Element.to_payload(card) == wanted)
  end

  test "so is the class of a slot" do
    assigns = %{class: "p-4"}
    payload = Element.to_payload(~HOB(<.titled><:title class="p-4">A</:title></.titled>))

    assert payload ==
             Element.to_payload(~HOB(<.titled><:title class={@class}>A</:title></.titled>))

    assert [%{attrs: %{style: style}}] = payload.children
    assert Map.new(style) == %{font_weight: :bold, padding: [:px, 16.0]}
  end

  property "a literal and {...} give a component the same assigns" do
    names =
      ~w(class style id label title value raster phx-click phx-change on_click variant data-x any_name)

    check all given <-
                uniq_list_of(tuple({member_of(names), filter(string(:printable), &readable?/1)}),
                  uniq_fun: &elem(&1, 0),
                  max_length: 5
                ),
              beside_a_class <- member_of(["", "p-4 flex", "nope"]) do
      given = List.keystore(given, "class", 0, {"class", beside_a_class})
      wanted = Map.new(given, fn {name, value} -> {String.to_atom(name), value} end)

      literal =
        Enum.map_join(given, " ", fn {name, value} -> ~s(#{name}="#{entities(value)}") end)

      braces = Enum.map_join(given, " ", fn {name, value} -> "#{name}={#{code(value)}}" end)

      for attributes <- [literal, braces] do
        assert component("<.given #{attributes} />") == Map.put(wanted, :children, [])

        assert %{row: [%{attrs: attrs}]} =
                 component("<.given><:row #{attributes}>a</:row></.given>")

        assert Map.new(attrs) == wanted
      end
    end
  end

  test "other values arrive as they are, and a name alone is true" do
    assigns = %{style: %{opacity: 0.5}}

    assert component("<.given open size={3} style={[opacity: 0.5]} class={[:a, nil]} />") ==
             %{open: true, size: 3, style: [opacity: 0.5], class: [:a, nil], children: []}

    assert %{style: %{opacity: 0.5}, class: "p-4"} = ~HOB(<.given class="p-4" style={@style} />)
  end

  test "children= is refused, for what stands between the tags would take its place" do
    error = assert_raise CompileError, fn -> component("<.given children={[1]} />") end

    assert error.description ==
             "a <.given> has no attribute children. Put {@children} between the tags"
  end

  # The element in a property is another each time, so it is compiled here.
  defp component(template) do
    # No module: an async test may run while its own is still being closed, and a template looks into it.
    env = %{__ENV__ | module: nil}

    {assigns, _binding} =
      template |> Hob.Template.compile(env) |> Code.eval_quoted([assigns: %{}], env)

    assigns
  end

  # Elixir 1.20 itself can't read a string that ends in U+0600 or one of 26 other characters that
  # belong to the one after them: it takes the closing quote for a part of it.
  defp readable?(text), do: match?({:ok, _text}, Code.string_to_quoted(inspect(text)))

  # LiveView's tokenizer counts braces inside strings too, so `style={"}"}` ends at the first one.
  defp code(text),
    do: text |> inspect() |> String.replace("{", "\\x7B") |> String.replace("}", "\\x7D")

  defp entities(text), do: text |> String.replace("&", "&amp;") |> String.replace(~s("), "&quot;")
end
