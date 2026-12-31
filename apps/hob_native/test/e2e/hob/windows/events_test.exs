defmodule Hob.Windows.EventsE2ETest do
  use Hob.TestSupport.Desktop.WindowCase, async: false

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

  test "what no window hears of is refused by name, and no window opens", %{windows: windows} do
    # ~HOB doesn't compile the first of them.
    for {attrs, message} <- [
          {["phx-scroll": "moved"], "phx-scroll on a div"},
          {[drag_id: "a"], "drag_id on a div"}
        ] do
      tree = %Hob.Element{type: :div, attrs: [id: "all"] ++ attrs}

      assert {:error, {%{message: said}, _stacktrace}} =
               open(windows, :refused, Shows, %{tree: tree})

      assert said =~ message
      assert Windows.whereis(windows, :refused) == nil
    end
  end
end
