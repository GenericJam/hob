defmodule Hob.Windows.EventsE2ETest do
  use Hob.TestSupport.Desktop.WindowCase, async: false

  import Hob.Template, only: [sigil_HOB: 2]

  alias Hob.TestSupport.Desktop.Shows
  alias Hob.TestSupport.Desktop.Told
  alias Hob.Windows

  test "clicks, and the tag comes back as it was", %{windows: windows} do
    for tag <- [:save, {:open, <<255, 0, "caf", 233>>}, "text", %{row: [1.5, nil]}, self()] do
      {:ok, id, pid} = open(windows, :told, Told, %{tag: tag, stay: false})
      :ok = click_at(id, 20.0, 20.0, [])
      assert_receive {:told, ^pid, {:click, ^tag, %{modifiers: []}}}, 5_000

      :ok = click_at(id, 20.0, 20.0, ["shift", "primary"])
      assert_receive {:told, ^pid, {:click, ^tag, %{modifiers: [:primary, :shift]}}}, 5_000
      :ok = Windows.close(windows, :told)
    end
  end

  test "what no element sends is refused by name, and no window opens", %{windows: windows} do
    for {tree, message} <- [
          # By hand: a template with it doesn't compile.
          {%Hob.Element{type: :div, attrs: [id: "all", "phx-hit-test": "moved"]},
           "phx-hit-test on a div"},
          {~HOB|<div id="all" on_drag_end={:a}></div>|, "on_drag_end on a div"}
        ] do
      assert {:error, {%{message: said}, _stacktrace}} =
               open(windows, :refused, Shows, %{tree: tree})

      assert said =~ message
      assert Windows.whereis(windows, :refused) == nil
    end
  end
end
