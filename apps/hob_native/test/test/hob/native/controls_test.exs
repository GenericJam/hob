defmodule Hob.Native.ControlsTest do
  use ExUnit.Case, async: true

  import Hob.Template, only: [sigil_HOB: 2]

  alias Hob.Element
  alias Hob.Native.Controls
  alias Hob.UI

  test "a host without controls names each control a tree uses once, at any depth" do
    tree =
      payload(~HOB"""
      <div>
        <text>Hello</text>
        <div>
          <UI.button id="a" label="A" />
          <UI.button id="b" label="B" />
          <UI.progress id="p" label="P" value={0.5} />
        </div>
      </div>
      """)

    for host <- [:vanilla, :headless] do
      message = Controls.refusal(tree, host)
      assert message =~ "a window uses UI.button, UI.progress."
      assert message =~ "host: #{inspect(host)}"
    end
  end

  test "nothing is said about a tree without controls, or about the host that has them" do
    assert Controls.refusal(payload(~HOB|<div><text>Hello</text></div>|), :vanilla) == nil

    assert Controls.refusal(
             payload(~HOB|<div><UI.button id="a" label="A" /></div>|),
             :gpui_component
           ) ==
             nil
  end

  defp payload(element), do: Element.to_payload(element)
end
