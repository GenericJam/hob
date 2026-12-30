defmodule Hob.DebugTest do
  use ExUnit.Case, async: true

  test "formats and queries authoritative trees without native state" do
    tree = %{
      type: :viewport,
      attrs: %{},
      children: [
        %{
          type: :div,
          attrs: %{id: "shell"},
          children: [
            %{
              type: :ui_button,
              attrs: %{id: "save", label: "Save", disabled: true},
              children: []
            },
            %{type: :text, attrs: %{}, children: ["Hello"]}
          ]
        }
      ]
    }

    assert %{type: :ui_button} = Hob.Tree.find(tree, id: "save")
    assert Enum.map(Hob.Tree.path(tree, id: "save"), & &1.type) == [:viewport, :div, :ui_button]

    assert Hob.Debug.format_tree(tree) ==
             "viewport\n  └─ div#shell\n    └─ ui_button#save \"Save\" [disabled]\n    └─ text \"Hello\"\n"
  end

  test "uses bounded inspection for snapshots, identities, and elements" do
    identity = Hob.Application.Identity.new!(id: "dev.hob.demo", name: "Demo")
    snapshot = %Hob.Snapshot{windows: [%{}], resources: %{"image" => %{}}}
    element = %Hob.Element{type: :ui_button, attrs: [id: "save", label: "Save"]}

    assert inspect(identity) == ~s(#Hob.Application.Identity<id="dev.hob.demo" name="Demo">)
    assert inspect(snapshot) == "#Hob.Snapshot<windows=1 resources=1>"
    assert inspect(element) =~ ~s(#Hob.Element<:ui_button#save label="Save")
  end
end
