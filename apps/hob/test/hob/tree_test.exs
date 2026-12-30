defmodule Hob.TreeTest do
  use ExUnit.Case, async: true

  test "queries struct and serialized trees through one traversal" do
    struct_tree = %Hob.Element{
      type: :div,
      attrs: [id: "root"],
      children: [%Hob.Element{type: :text, children: ["Hello"]}]
    }

    map_tree = Hob.Element.to_payload(struct_tree)

    for tree <- [struct_tree, map_tree] do
      assert Hob.Tree.find!(tree, id: "root").type == :div
      assert length(Hob.Tree.all(tree, type: :text)) == 1
      assert Enum.map(Hob.Tree.path(tree, type: :text), & &1.type) == [:div, :text]
    end
  end
end
