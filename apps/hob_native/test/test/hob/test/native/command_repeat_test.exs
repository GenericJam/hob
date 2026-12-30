defmodule Hob.Test.Native.CommandRepeatTest do
  use Hob.Test,
    native: [
      size: {480, 200},
      commands: [
        Hob.Command.new("scan", "space"),
        Hob.Command.new("save", "enter", priority: :window),
        Hob.Command.new("next_page", "right"),
        Hob.Command.new("previous_page", "left", repeat: false),
        Hob.Command.new("zoom", "z", repeat: true)
      ]
    ]

  defmodule ToolbarView do
    use Hob.View

    @impl Hob.View
    def render(_assigns) do
      ~HOB"""
      <div class="flex gap-2">
        <button id="retry" phx-click="retry" accessibility_label="Retry">Retry</button>
        <div id="empty" class="w-[200px] h-[60px]"></div>
      </div>
      """
    end
  end

  setup %{ui: ui} do
    render(ui, ToolbarView, %{})
    settle(ui)
    :ok
  end

  test "a held Space or Enter runs its command once per press", %{ui: ui} do
    press(ui, :space, repeat: 5)
    assert_receive {:hob, ^ui, {:event, %{type: :command, event: "scan"} = scan}}
    refute Map.has_key?(scan, :value)
    refute_receive {:hob, ^ui, {:event, %{type: :command, event: "scan"}}}, 100

    press(ui, :enter, repeat: 5)
    assert_receive {:hob, ^ui, {:event, %{type: :command, event: "save"}}}
    refute_receive {:hob, ^ui, {:event, %{type: :command, event: "save"}}}, 100

    # The next press runs it again.
    press(ui, :space)
    assert_receive {:hob, ^ui, {:event, %{type: :command, event: "scan"}}}
  end

  test "repeat: false makes any key's command once per press", %{ui: ui} do
    press(ui, :arrow_left, repeat: 3)
    assert_receive {:hob, ^ui, {:event, %{type: :command, event: "previous_page"}}}
    refute_receive {:hob, ^ui, {:event, %{type: :command, event: "previous_page"}}}, 100
  end

  test "a repeating command runs for each repeat, which says repeat: true", %{ui: ui} do
    press(ui, :arrow_right, repeat: 2)
    assert_receive {:hob, ^ui, {:event, %{type: :command, event: "next_page"} = first}}
    refute Map.has_key?(first, :value)

    for _repeat <- 1..2 do
      assert_receive {:hob, ^ui,
                      {:event, %{type: :command, event: "next_page", value: %{repeat: true}}}}
    end

    refute_receive {:hob, ^ui, {:event, %{type: :command, event: "next_page"}}}, 100

    press(ui, "z", repeat: 1)
    assert_receive {:hob, ^ui, {:event, %{type: :command, event: "zoom"} = zoom}}
    refute Map.has_key?(zoom, :value)

    assert_receive {:hob, ^ui, {:event, %{type: :command, event: "zoom", value: %{repeat: true}}}}
  end

  test "a held window-priority key stays the command's: the focused button gets none of it",
       %{ui: ui} do
    press(ui, :tab)
    assert %{id: "retry"} = accessible(ui, :focused)

    press(ui, :enter, repeat: 4)
    assert_receive {:hob, ^ui, {:event, %{type: :command, event: "save"}}}
    refute_receive {:hob, ^ui, {:event, %{type: :command, event: "save"}}}, 100
    refute_received {:hob, ^ui, {:event, %{type: :click, event: "retry"}}}
  end
end
