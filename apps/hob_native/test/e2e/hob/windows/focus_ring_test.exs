defmodule Hob.Windows.FocusRingE2ETest do
  # WCAG 1.4.11: who uses the keyboard sees where the focus is, at 3 to 1, on each control in both modes.
  # Measured from what is on the screen, for a colour in the theme can be drawn half clear.
  use Hob.TestSupport.Desktop.WindowCase, async: false

  import Hob.Template
  import Hob.TestSupport.Desktop.EventCase

  alias Hob.Native.Backend
  alias Hob.TestSupport.Desktop.Linux
  alias Hob.Windows

  @controls ~w(checkbox radio switch slider plain primary ghost input select area)

  @tag x11()
  test "the ring of each control is seen", %{windows: windows} do
    view = fn assigns ->
      ~HOB"""
      <div id="page" class="flex flex-col gap-3 p-4 w-full h-full">
        <Hob.UI.checkbox id="checkbox" label="Checkbox" checked={false} on_change={:a} />
        <Hob.UI.radio_group
          id="radio"
          label="Radio"
          value="one"
          options={[%{value: "one", label: "One"}]}
          on_change={:b}
        />
        <Hob.UI.switch id="switch" label="Switch" checked={false} on_change={:c} />
        <Hob.UI.slider id="slider" label="Slider" value={50} min={0} max={100} on_change={:d} />
        <Hob.UI.button id="plain" label="Plain" on_click={:e} />
        <Hob.UI.button id="primary" label="Primary" variant="primary" on_click={:f} />
        <Hob.UI.button id="ghost" label="Ghost" variant="ghost" on_click={:g} />
        <Hob.UI.input id="input" label="Input" value="" on_change={:h} />
        <Hob.UI.select id="select" label="Select" value="one" options={[%{value: "one", label: "One"}]} on_change={:i} />
        <button id="area" class="w-20 h-6" on_click={:j}><text>Area</text></button>
      </div>
      """
    end

    live = live(windows, %{}, view)

    for {mode, scale} <- [light: 1, dark: 1, light: 1.5] do
      :ok = Windows.set_appearance(windows, mode)
      :ok = Windows.set_ui_scale(windows, scale)
      Linux.resize!(live.window, round(420 * scale), round(560 * scale))
      # A click on nothing takes the focus away.
      click_at(live.id, 300.0 * scale, 550.0 * scale, [])
      without = Map.new(@controls, &{&1, picture(live, &1)})

      # The ring is where Tab has changed something.
      seen =
        for _ <- 1..(length(@controls) + 1), reduce: %{} do
          seen ->
            keys(live, "Tab")

            for id <- @controls,
                {contrast, pixels} <- [change(without[id], picture(live, id))],
                pixels >= 20,
                into: seen,
                do: {id, contrast}
        end

      assert @controls -- Map.keys(seen) == []
      faint = Enum.filter(seen, fn {_id, contrast} -> contrast < 3.0 end)
      assert faint == [], "#{mode}, #{scale}: #{inspect(faint)}"
    end
  end

  # The pixels of an element, and of 4 points around it.
  defp picture(live, id) do
    drawn(live.windows, live.id)
    runtime = await_drawn(live.id)
    # Nothing that moves, such as a ring that fades in or a caret.
    {:ok, _status} = Backend.clock(runtime, "finish", 0, "hide")
    place = element(live.id, id)
    region = [place.x - 4, place.y - 4, place.width + 8, place.height + 8]
    {:ok, %{png: png}} = Backend.capture_window(runtime, live.id, region)
    {:ok, _width, _height, pixels} = Backend.decode_image(png)
    for <<red, green, blue, _alpha <- pixels>>, do: {red, green, blue}
  end

  # The contrast of the change that most pixels share, and how many do.
  defp change(before, now) do
    changed = before |> Enum.zip(now) |> Enum.reject(fn {was, is} -> was == is end)

    if changed == [] do
      {1.0, 0}
    else
      {{was, is}, count} = changed |> Enum.frequencies() |> Enum.max_by(&elem(&1, 1))
      {Float.round(contrast(was, is), 2), count}
    end
  end

  defp contrast(one, other) do
    [darker, lighter] = Enum.sort([luminance(one), luminance(other)])
    (lighter + 0.05) / (darker + 0.05)
  end

  defp luminance({red, green, blue}) do
    [red, green, blue] =
      for channel <- [red, green, blue] do
        channel = channel / 255

        if channel <= 0.04045,
          do: channel / 12.92,
          else: :math.pow((channel + 0.055) / 1.055, 2.4)
      end

    0.2126 * red + 0.7152 * green + 0.0722 * blue
  end
end
