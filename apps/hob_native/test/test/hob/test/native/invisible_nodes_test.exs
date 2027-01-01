defmodule Hob.Test.Native.InvisibleNodesTest do
  # What nobody can see or click isn't told to screen readers (#125). `Hob.Window.Shown` has the same
  # rule for clicks.
  use Hob.Test, native: [size: {400, 300}]

  defmodule View do
    use Hob.View

    alias Hob.UI

    @impl Hob.View
    def render(assigns) do
      ~HOB"""
      <div class="group flex flex-col">
        <div class={@class}>
          <UI.button id="in-box" label="In a box" phx-click="in-box" />
          <div><text>Words</text></div>
        </div>
        <UI.button id="itself" label="Itself" class={@class} phx-click="itself" />
        <div id="named" accessibility_role="status" accessibility_label="Named" class={@class}></div>
      </div>
      """
    end
  end

  for class <- ["", "invisible group-hover:visible", "invisible group-active:visible"] do
    test "with class #{inspect(class)} a box and what is in it is told", %{ui: ui} do
      assert ["In a box", "Words", "Named"] -- told(ui, unquote(class)) == []
    end
  end

  for class <- [
        "hidden",
        "invisible",
        "invisible hover:visible",
        "invisible group-hover:bg-red-500"
      ] do
    test "with class #{inspect(class)} none of it is", %{ui: ui} do
      assert told(ui, unquote(class)) == []
    end
  end

  # It takes no state styles, so nothing ever shows it.
  test "a control isn't shown by its group, nor told", %{ui: ui} do
    refute "Itself" in told(ui, "invisible group-hover:visible")
  end

  test "what is shown again is told again", %{ui: ui} do
    assert told(ui, "invisible") == []
    assert told(ui, "") == ["In a box", "Words", "Itself", "Named"]
  end

  defp told(ui, class) do
    render(ui, View, %{class: class})

    for {name, target} <- [
          {"In a box", "in-box"},
          {"Words", [name: "Words"]},
          {"Itself", "itself"},
          {"Named", [name: "Named"]}
        ],
        accessible(ui, target),
        do: name
  end
end
