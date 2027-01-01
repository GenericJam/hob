defmodule Hob.Inspector.DisabledTest do
  # What the inspector says can be used. That a real click agrees is the E2E test
  # `test_helpers_test.exs`.
  use ExUnit.Case, async: true

  alias Hob.Inspector.Model

  test "a part is disabled with what it belongs to, a control by itself" do
    tree =
      node(:ui_virtual_list, %{disabled: true}, [
        node(:ui_virtual_list_item, %{}, [
          node(:div, %{}, [node(:text, %{}, ["plain"])]),
          node(:ui_button, %{}, [node(:text, %{}, ["in a button"])]),
          node(:div, %{"phx-click": "open"}, [])
        ])
      ])

    assert enabled(tree) == [
             ui_virtual_list: false,
             ui_virtual_list_item: false,
             div: false,
             text: false,
             ui_button: true,
             text: true,
             div: true
           ]
  end

  test "what is in an open part of a disabled accordion works, its head doesn't" do
    tree =
      node(:ui_accordion, %{disabled: true}, [
        node(:ui_accordion_item, %{}, [node(:text, %{}, ["read me"]), node(:ui_checkbox, %{}, [])])
      ])

    assert enabled(tree) ==
             [ui_accordion: false, ui_accordion_item: false, text: true, ui_checkbox: true]
  end

  test "a button that loads takes no click" do
    assert enabled(node(:ui_button, %{loading: true}, [])) == [ui_button: false]
    assert enabled(node(:ui_button, %{loading: false}, [])) == [ui_button: true]
  end

  defp node(type, attrs, children), do: %{type: type, attrs: attrs, children: children}

  # By the order of the tree, which is how the native side numbers what it draws.
  defp enabled(tree) do
    tags = tags(tree)

    elements =
      for {tag, index} <- Enum.with_index(tags) do
        %{
          id: nil,
          index: index,
          tag: Atom.to_string(tag),
          x: 0.0,
          y: 0.0,
          width: 10.0,
          height: 10.0,
          order: index,
          features: [],
          label: nil,
          text: nil
        }
      end

    layout = %{frame: 1, width: 100, height: 100, elements: elements}
    for element <- Model.build(layout, tree).elements, do: {element.type, element.enabled}
  end

  defp tags(%{type: type, children: children}), do: [type | Enum.flat_map(children, &tags/1)]
  defp tags(_text), do: []
end
