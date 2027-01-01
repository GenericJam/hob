defmodule Hob.Windows.IconE2ETest do
  # Icons in real windows, read from their pixels: at scale 1 and 1.5, in the light and in the dark.
  use Hob.TestSupport.Desktop.WindowCase, async: false

  alias Hob.Native.Backend
  alias Hob.Native.GPUI
  alias Hob.Windows

  defmodule Icons do
    @moduledoc false
    use Hob.Window

    import Hob.UI, only: [icon: 1]

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div id="page" class="flex w-full h-full gap-2 p-2">
        <div id="half" class="flex w-10 h-10"><.icon file="test/support/fixtures/left_half.svg" class="size-10" /></div>
        <div id="wide" class="flex w-10 h-10"><.icon file="test/support/fixtures/wide.svg" class="size-10" /></div>
        <div id="lit" class="flex w-10 h-10 text-[#336699] hover:text-[#cc3300] dark:text-[#99ccff]">
          <.icon file="test/support/fixtures/left_half.svg" class="size-10" />
        </div>
        <div id="own" class="flex w-10 h-10 text-[#336699]">
          <.icon file="test/support/fixtures/left_half.svg" class="size-10 text-[#00aa00] hover:text-[#aa00aa]" />
        </div>
        <div id="trash" class="flex w-6 h-6"><.icon name="trash" class="size-6" /></div>
      </div>
      """
    end

    @impl Hob.Window
    def handle_info(_message, socket), do: {:noreply, socket}
  end

  defmodule Controls do
    @moduledoc false
    use Hob.Window

    import Hob.UI

    require Hob.Icon

    @impl Hob.Window
    def render(assigns) do
      ~HOB"""
      <div id="page" class="flex items-start w-full h-full gap-2 p-2">
        <.button :for={{id, variant, off?} <- buttons()} id={id} variant={variant} disabled={off?} size="icon" label={id} icon={bar()} on_click={:a} />
        <.tabs id="tabs" value="a" options={[%{label: ".", value: "a", icon: bar()}]} on_change={:a} />
      </div>
      """
    end

    defp buttons,
      do: [{"plain", "ghost", false}, {"primary", "primary", false}, {"off", "ghost", true}]

    # Twice as wide as high, so its middle is filled.
    defp bar, do: Hob.Icon.from_file("test/support/fixtures/wide.svg")

    @impl Hob.Window
    def handle_info(_message, socket), do: {:noreply, socket}
  end

  # The theme's own colours for the text and the window.
  @ink %{light: {0x0A, 0x0A, 0x0A}, dark: {0xFA, 0xFA, 0xFA}}
  @paper %{light: {0xFF, 0xFF, 0xFF}, dark: {0x0A, 0x0A, 0x0A}}

  test "an icon has its shape and the colour of the text, at each scale and in each mode", %{
    windows: windows
  } do
    {:ok, id, _pid} = open(windows, :icons, Icons, %{})

    for scale <- [1, 1.5], mode <- [:light, :dark] do
      :ok = Windows.set_ui_scale(windows, scale)
      :ok = Windows.set_appearance(windows, mode)
      assert eventually(fn -> element(id, "half").width == 40 * scale end)
      aside(id)
      {ink, paper} = {@ink[mode], @paper[mode]}
      lit = if mode == :light, do: {0x33, 0x66, 0x99}, else: {0x99, 0xCC, 0xFF}

      for {name, x, y, color} <- [
            # Left of the middle is the shape, and right of it nothing.
            {"half", 0.05, 0.05, ink},
            {"half", 0.45, 0.95, ink},
            {"half", 0.55, 0.5, paper},
            # Twice as wide as high, in the middle of a square.
            {"wide", 0.05, 0.5, ink},
            {"wide", 0.95, 0.3, ink},
            {"wide", 0.5, 0.2, paper},
            {"wide", 0.5, 0.8, paper},
            {"lit", 0.25, 0.5, lit},
            {"own", 0.25, 0.5, {0x00, 0xAA, 0x00}}
          ] do
        assert {name, x, y, scale, mode, color} ==
                 {name, x, y, scale, mode, shown(id, name, x, y, color)}
      end

      # The lid of the trash is a line across it, a quarter of the way down.
      assert dark_share(id, "trash", mode) > 0.1
      assert dark_share(id, "trash", mode) < 0.5
    end
  end

  test "it changes with the pointer over what it is in, and over itself", %{windows: windows} do
    {:ok, id, _pid} = open(windows, :icons, Icons, %{})
    :ok = Windows.set_appearance(windows, :light)

    for {name, still, under} <- [
          {"lit", {0x33, 0x66, 0x99}, {0xCC, 0x33, 0x00}},
          {"own", {0x00, 0xAA, 0x00}, {0xAA, 0x00, 0xAA}}
        ] do
      aside(id)
      assert shown(id, name, 0.25, 0.5, still) == still
      point_at(id, place(id, name, 0.25, 0.5))
      assert shown(id, name, 0.25, 0.5, under) == under
    end
  end

  test "in a control it has the colour of the control's text, and fades as that does", %{
    windows: windows
  } do
    {:ok, id, _pid} = open(windows, :controls, Controls, %{})

    for scale <- [1, 1.5], mode <- [:light, :dark] do
      :ok = Windows.set_ui_scale(windows, scale)
      :ok = Windows.set_appearance(windows, mode)
      assert eventually(fn -> element(id, "plain").width == 32 * scale end)
      aside(id)
      paper = @paper[mode]
      ink = if mode == :light, do: {0x17, 0x17, 0x17}, else: {0xFA, 0xFA, 0xFA}

      assert {scale, mode, shown(id, "plain", 0.5, 0.5, ink)} == {scale, mode, ink}
      # A control's icon is as wide as its place, and this one half as high.
      assert shown(id, "plain", 0.5, 0.3, paper) == paper

      on_primary = if mode == :light, do: {0xFA, 0xFA, 0xFA}, else: {0x17, 0x17, 0x17}
      assert shown(id, "primary", 0.5, 0.5, on_primary) == on_primary

      {faded, _, _} = pixel(id, place(id, "off", 0.5, 0.5))
      assert faded in 0x30..0xD0, "#{mode}, #{scale}: #{faded}"

      # Before the label of the first tab, which is only a dot.
      assert dark_share(id, "tabs", mode, 36 * scale) > 0.05
    end
  end

  # The colour at a part of an element, once it is the expected one, or what is there instead.
  defp shown(id, name, x, y, expected) do
    point = place(id, name, x, y)
    eventually(fn -> pixel(id, point) == expected end, 40)
    pixel(id, point)
  end

  defp place(id, name, x, y) do
    place = element(id, name)
    {place.x + place.width * x, place.y + place.height * y}
  end

  defp aside(id), do: point_at(id, {395.0, 295.0})

  defp point_at(id, {x, y}) do
    {:ok, runtime} = GPUI.runtime(id)
    {:ok, _ok} = Backend.inject_input(runtime, id, ["move", "", ""], [x, y, 0.0, 0.0, 0.0], [])
  end

  # How much of an element is rather the colour of the text than that of the window.
  defp dark_share(id, name, mode, width \\ nil) do
    place = element(id, name)
    region = [place.x, place.y, width || place.width, place.height]
    {:ok, %{png: png}} = Backend.capture_window(await_drawn(id), id, region)
    {:ok, width, height, pixels} = Backend.decode_image(png)
    inked = for <<red, _rest::24 <- pixels>>, red < 128 == (mode == :light), do: red
    length(inked) / (width * height)
  end
end
