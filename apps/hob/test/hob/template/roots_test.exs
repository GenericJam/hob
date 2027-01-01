defmodule Hob.Template.RootsTest do
  use Hob.Test, async: true

  alias Hob.Window.Overflow

  defmodule Main do
    @moduledoc false
    use Hob.Window

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div id="bar">Menu</div>
      <div :if={@asking} id="ask" on_click={:yes}>Sure?</div>
      <.rows items={@items} />
      {@items |> length() |> to_string()} left
      """
    end

    defp rows(assigns) do
      ~HOB"""
      <div :for={item <- @items} id={item} on_click={{:open, item}}>{item}</div>
      <text>Total</text>
      """
    end

    @impl Hob.Window
    def handle_info({:click, :yes, _info}, socket), do: {:noreply, assign(socket, asking: false)}

    def handle_info({:click, {:open, item}, _}, socket),
      do: {:noreply, assign(socket, open: item)}

    def handle_info(_event, socket), do: {:noreply, socket}
  end

  defp shown(body, kind \\ "Window") do
    name = "Hob.Template.RootsTest.Made#{System.unique_integer([:positive])}"

    code =
      "defmodule #{name} do\nuse Hob.#{kind}\ndef render(assigns), do: ~HOB'''\n#{body}\n'''\nend"

    [{module, _code}] = Code.compile_string(code)
    module
  end

  describe "in a window" do
    test "several elements stand in one that fills it, one below the other" do
      window = open_window!(Main, %{asking: true, items: ["a", "b"]})
      %{type: :div, attrs: attrs, children: children} = tree(window)

      assert Enum.sort(attrs.style) ==
               Enum.sort(width: :full, height: :full, display: :flex, flex_direction: :column)

      assert Map.keys(attrs) == [:style]
      assert for(%{attrs: %{id: id}} <- children, do: id) == ["bar", "ask", "a", "b"]
      assert text(window) == "Menu Sure? a b Total 2 left"
    end

    test "their events arrive, and the one around them stays as they come and go" do
      window = open_window!(Main, %{asking: true, items: ["a"]})
      assert window |> click(text: "a") |> assigns() |> Map.get(:open) == "a"
      before = tree(window).attrs
      click(window, :yes)
      refute has_element?(window, id: "ask")
      assert tree(window).attrs == before
      assert Hob.Tree.path(window, id: "a") |> length() == 2
    end

    test "a :for, a <template> and a text at the root are shown too" do
      for {body, words} <- [
            {~s|<div :for={n <- 1..2} on_click={n}>{n}</div>|, "1 2"},
            {~s|<template><div on_click={:a}>a</div>b</template>|, "a b"},
            {"Hello", "Hello"},
            {"<div :if={false}>a</div>\n<div :else>b</div>", "b"}
          ] do
        window = open_window!(shown(body))
        assert %{type: :div, attrs: %{style: _filled}} = tree(window)
        assert text(window) == words
      end

      assert window = open_window!(shown(~s|<div :for={n <- 1..2} on_click={n}>{n}</div>|))
      assert all(window, on_click: 2) != []
    end
  end

  test "one with h-full may get smaller than what is in it, in the dark too" do
    body = ~s|<div>a</div><div class="h-full">b</div><div class="h-full min-h-8 dark:h-4">c</div>|
    [a, b, c] = open_window!(shown(body)) |> tree() |> Map.get(:children)
    assert a.attrs[:style] == nil
    assert Enum.sort(b.attrs.style) == [height: :full, min_height: [:px, 0.0]]
    assert c.attrs.style[:min_height] == [:rem, 2.0] or c.attrs.style[:min_height] == [:px, 32.0]
  end

  test "in a view they stand in one element too" do
    module = shown(~s|<div id="a" phx-click="go">a</div><div id="b">b</div>|, "View")
    payload = Hob.Element.to_payload(module.render(%{}))
    assert %{type: :div, attrs: %{style: style}, children: [%{attrs: %{id: "a"}}, _b]} = payload
    assert style[:flex_direction] == :column
    refute Keyword.has_key?(style, :height)
  end

  test "what a component returns can be looked through" do
    roots = shown(~s|<div id="a">One</div><div id="b">Two</div> three|).render(%{})
    assert [%Hob.Element{}, %Hob.Element{} | _text] = roots
    assert find!(roots, id: "b").children == ["Two"]
    assert find!(roots, text: "One").attrs[:id] == "a"
    assert [%{type: :div}] = Hob.Tree.path(roots, id: "b")
    assert text(roots) == "One Two"
  end

  test "an empty template is an error at its line" do
    error = assert_raise(CompileError, fn -> shown("  <!-- nothing -->") end)
    assert %{line: 4, description: "a ~HOB with nothing in it" <> _advice} = error
  end

  test "a list that stands between tags unflattened is still refused" do
    element = %Hob.Element{type: :div, children: [["a"]]}
    assert_raise ArgumentError, ~r/it is a list/, fn -> Hob.Element.to_payload(element) end
  end

  test "what doesn't fit is told without the element that nobody wrote" do
    tree = Hob.Window.Tree.encode(shown(~s|<div>a</div><div>b</div>|).render(%{}))

    assert [whole] = Overflow.sentences(tree, %{down: {10, 0, 0}})
    assert whole =~ ~s|Put everything in render/1 into one <div class="overflow-y-auto">|
    assert [second] = Overflow.sentences(tree, %{down: {10, 0, 3}})
    assert second =~ ~s|Give the 2nd <div> of render/1 class="overflow-y-auto"|
  end
end
