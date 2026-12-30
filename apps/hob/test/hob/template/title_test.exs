defmodule Hob.Template.TitleTest do
  use ExUnit.Case, async: true

  import Hob.Template, only: [sigil_HOB: 2]

  test "elements and buttons carry a title to the native renderer" do
    assert %Hob.Element{type: :div, attrs: attrs, children: [button]} =
             ~HOB"""
             <div class="truncate" title="Taxes and other documents">
               <button id="place" title="Save to Taxes and other documents" phx-click="pick">Taxes</button>
             </div>
             """

    assert attrs[:title] == "Taxes and other documents"
    assert %Hob.Element{type: :button, attrs: button_attrs} = button
    assert button_attrs[:title] == "Save to Taxes and other documents"

    assert %{attrs: %{title: "Taxes and other documents"}} =
             Hob.Element.to_payload(%Hob.Element{type: :div, attrs: attrs, children: []})
  end

  test "a title must be a string" do
    assert_raise ArgumentError, ~r/title/, fn ->
      title = 42

      Hob.Element.to_payload(~HOB"""
      <span title={title}>Taxes</span>
      """)
    end
  end
end
