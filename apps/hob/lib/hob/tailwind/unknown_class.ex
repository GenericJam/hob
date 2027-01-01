defmodule Hob.Tailwind.UnknownClass do
  @moduledoc """
  What to say about a class that hob doesn't know, in the log and while a template compiles.

  It names what hob has in its place, if there is something, and else the class that may have been meant.
  """

  alias Hob.StateStyle
  alias Hob.Tailwind
  alias Hob.Tailwind.Palette

  # Names of Tailwind that hob has another way for, each up to the first "-" or in full. Every class="..."
  # in them is one that hob knows; a test looks.
  @instead [
    {~w(grid-cols grid-rows grid-flow col row auto-cols auto-rows),
     ~s(what stands side by side goes into a class="flex", and rows of it into a class="flex flex-col")},
    {~w(z), "what has to lie on top goes into a <layer>, with priority={...}"},
    {~w(fixed sticky), "what stays in its place goes beside the <scroll>, or into a <layer>"},
    {~w(overflow-visible), ~s(leave it out: only class="overflow-hidden" cuts off)},
    {~w(overflow-auto overflow-scroll overflow-x overflow-y), "a <scroll> is what scrolls"},
    {~w(space-x space-y),
     ~s(the parent sets the space between its children, with class="flex gap-2")},
    {~w(divide), "put a <.separator /> of Hob.UI between"},
    {~w(mx-auto m-auto), ~s(the parent centers it, with class="flex flex-col items-center")},
    {~w(my-auto), ~s(the parent centers it, with class="flex items-center")},
    {~w(ml-auto mr-auto), ~s(put <div class="flex-1" /> beside it in a class="flex")},
    {~w(mt-auto mb-auto), ~s(put <div class="flex-1" /> beside it in a class="flex flex-col")},
    {~w(self justify-self), ~s(give it a parent of its own, as with class="flex justify-end")},
    {~w(place-items place-content), ~s(write class="flex items-center justify-center")},
    {~w(text-wrap), ~s(write class="whitespace-normal")},
    {~w(text-nowrap), ~s(write class="whitespace-nowrap")},
    {~w(italic underline line-through overline not-italic no-underline),
     "UI.rich_text has runs with font_style, underline and strikethrough"},
    {~w(uppercase), "write String.upcase(...)"},
    {~w(lowercase), "write String.downcase(...)"},
    {~w(capitalize), "write String.capitalize(...)"},
    {~w(line-clamp), ~s(class="truncate" cuts a text to one line)},
    {~w(inline inline-block inline-flex),
     ~s(words run on in a <text>, and other things stand side by side in a class="flex")},
    {~w(flex-grow-0), ~s(write class="grow-0")},
    {~w(flex-grow), ~s(write class="grow")},
    {~w(flex-shrink-0), ~s(write class="shrink-0")},
    {~w(flex-shrink), ~s(write class="shrink")},
    {~w(w-screen), ~s(write class="w-full" on each element from the outermost)},
    {~w(h-screen min-h-screen), ~s(write class="h-full" on each element from the outermost)},
    {~w(w-auto h-auto w-fit h-fit), "leave it out: an element is as large as what is in it"},
    {~w(border-t border-b border-l border-r border-x border-y),
     ~s(a border goes all around. A line is <div class="h-[1px] bg-gray-300" />)},
    {~w(ring), ~s(there is class="border border-blue-500")},
    {~w(shadow), ~s(only controls have shadows; class="shadow-none" takes one away)},
    {~w(-m -mx -my -mt -mr -mb -ml), "a margin can't be negative"},
    {~w(transition duration ease delay animate),
     "an element comes in with motion_request={...} and motion_from_opacity={...}"},
    {~w(backdrop-blur blur), "a <.frost> of Hob.UI blurs what is behind it"}
  ]

  @lengths ~w(w h size min-w max-w min-h max-h basis)
  @spacings ~w(p px py pt pr pb pl m mx my mt mr mb ml gap gap-x gap-y)
  @places ~w(inset inset-x inset-y top right bottom left)
  # In pixels; these stand for no number of hob's.
  @widths %{
    "xs" => 320,
    "sm" => 384,
    "md" => 448,
    "lg" => 512,
    "xl" => 576,
    "2xl" => 672,
    "3xl" => 768,
    "4xl" => 896,
    "5xl" => 1024,
    "6xl" => 1152,
    "7xl" => 1280
  }
  @texts %{"4xl" => 36, "5xl" => 48, "6xl" => 60, "7xl" => 72, "8xl" => 96, "9xl" => 128}
  @corners %{"xl" => 12, "2xl" => 16, "3xl" => 24}

  @doc "The message, a sentence or two."
  @spec message(String.t()) :: String.t()
  def message(class) do
    case without(class, "disabled") do
      nil -> say(class, reason(class))
      plain -> disabled(class, plain)
    end
  end

  defp say(class, nil), do: "hob has no class #{class}"
  defp say(class, {:meant, nearest}), do: "hob has no class #{class}; did you mean #{nearest}?"
  defp say(class, hint), do: "hob has no class #{class}: #{hint}"

  # The class without this variant, or nil if it has none. `dark:` stands before or after a state.
  defp without(class, variant) do
    {variants, plain} = class |> String.split(":") |> Enum.split(-1)
    if variant in variants, do: Enum.join(List.delete(variants, variant) ++ plain, ":")
  end

  defp reason(class) do
    case {without(class, "dark"), String.split(class, ":", parts: 2)} do
      {nil, [variant, inner]} -> state(variant, inner)
      {nil, [_plain]} -> hint(class)
      {plain, _parts} -> dark(plain)
    end
  end

  # ── Variants ──────────────────────────────────────────────────────────────

  defp disabled(class, inner) do
    if Tailwind.normalize(inner).unknown == [],
      do: say(class, ~s(write class={[@disabled && "#{inner}"]})),
      else: message(inner)
  end

  defp dark(""), do: nil

  defp dark(plain) do
    cond do
      Tailwind.normalize(plain).unknown != [] ->
        dark_reason(reason(plain))

      plain =~ ~r/\Agroup(\/|\z)/ ->
        ~s(an element is a group in both modes: write class="#{plain}")

      # Known alone, so it is a second group for its state.
      plain =~ ":" and without(plain, "dark") == nil ->
        paints()

      true ->
        {:meant, plain}
    end
  end

  defp dark_reason({:meant, nearest}), do: {:meant, "dark:" <> nearest}
  defp dark_reason(hint), do: hint

  defp state(variant, inner) do
    with %{unknown: [^inner]} <- Tailwind.normalize(inner),
         {:meant, nearest} <- hint(inner),
         %{unknown: []} <- Tailwind.normalize("#{variant}:#{nearest}") do
      {:meant, "#{variant}:#{nearest}"}
    else
      _the_variant_itself -> paints()
    end
  end

  defp paints do
    variants = Enum.map_join(StateStyle.states(), ", ", &"#{StateStyle.variant(&1)}:")
    properties = Enum.map_join(StateStyle.properties(), ", ", &Atom.to_string/1)

    "a state variant (#{variants}) takes one class that only paints: bg-*, text-<colour>, " <>
      "border-<colour>, opacity-*, visible or invisible, setting #{properties}; an element follows " <>
      "one group per group state"
  end

  # ── What to write ─────────────────────────────────────────────────────────

  defp hint(class), do: instead(class) || value(class) || nearest(class)

  defp instead(class) do
    Enum.find_value(@instead, fn {names, hint} -> if of_tailwind?(class, names), do: hint end)
  end

  defp of_tailwind?(class, names),
    do: Enum.any?(names, &(class == &1 or String.starts_with?(class, &1 <> "-")))

  # The name before the value is one that hob has.
  defp value(class) do
    case split(class) do
      {"rounded", value} -> corners(value)
      {"text", value} when is_map_key(@texts, value) -> pixels("text", @texts[value])
      {name, value} when name in ["text", "bg", "border"] -> color(name, value)
      {"opacity", _value} -> "it takes a percentage, as in #{example("opacity-50")}"
      {"leading", value} -> line_height(value)
      {name, value} -> size(name, value)
    end
  end

  defp size(name, value) when name in @lengths, do: length(name, value)
  defp size(name, _value) when name in @spacings, do: number(name)

  defp size(name, _value) when name in @places,
    do: "#{number(name)}, or #{example("#{name}-full")}"

  defp size(_another, _value), do: nil

  # At the last "-" before the value: `gap-x-wide` is `gap-x` with `wide`.
  defp split(class) do
    Enum.find_value(
      ~w(rounded text bg border opacity leading) ++
        Enum.sort_by(@lengths ++ @spacings ++ @places, &(-byte_size(&1))),
      {class, nil},
      fn name ->
        if String.starts_with?(class, name <> "-"),
          do:
            {name,
             binary_part(class, byte_size(name) + 1, byte_size(class) - byte_size(name) - 1)}
      end
    )
  end

  # A number is steps of 4 pixels in Tailwind.
  defp line_height(value) do
    case Integer.parse(value) do
      {steps, ""} when steps > 0 -> pixels("leading", steps * 4)
      _no_number -> ~s(it takes none to loose, or pixels, as in class="leading-[18px]")
    end
  end

  defp corners(value) when is_map_key(@corners, value), do: pixels("rounded", @corners[value])
  defp corners(_value), do: ~s(it takes none, sm, md, lg, full or pixels: class="rounded-[10px]")

  defp length(name, "px"), do: pixels(name, 1)
  defp length(name, value) when is_map_key(@widths, value), do: pixels(name, @widths[value])

  defp length(name, _value),
    do: "#{number(name)}, a part, as in #{example("#{name}-1/2")}, or #{example("#{name}-full")}"

  defp pixels(name, pixels), do: "write #{example("#{name}-[#{pixels}px]")}"

  defp number(name),
    do:
      "it takes steps of 4 pixels, as in #{example("#{name}-2")}, or pixels, as in #{example("#{name}-[1px]")}"

  defp color(name, value) do
    colors = Palette.colors()
    nearest = Hob.Nearest.find(value, Map.keys(colors))

    cond do
      is_map_key(colors, "#{value}-500") -> {:meant, "#{name}-#{value}-500"}
      nearest -> {:meant, "#{name}-#{nearest}"}
      true -> "it takes #{besides(name)}a colour, as in #{example("#{name}-blue-500")}"
    end
  end

  defp besides("text"), do: "a size, as in #{example("text-sm")}, or "
  defp besides("border"), do: "a width of 0, 2, 4 or 8 pixels, or "
  defp besides("bg"), do: ""

  # Names of Tailwind that hob has nothing for. What looks like them is something else.
  @others ~w(
    justify-stretch justify-normal justify-items whitespace-pre whitespace-break-spaces font-thin
    font-extralight font-sans font-serif font-mono cursor-auto cursor-none cursor-wait cursor-help
    cursor-progress cursor-cell cursor-crosshair cursor-copy cursor-alias cursor-grab cursor-grabbing
    cursor-zoom cursor-context-menu cursor-no-drop cursor-vertical-text cursor-all-scroll cursor-row-resize
    cursor-col-resize grow shrink overflow-clip content
  )

  # Nearer than for other names: many classes look alike, and have little to do with each other.
  defp nearest(class) do
    nearest = if not of_tailwind?(class, @others), do: Hob.Nearest.find(class, Tailwind.fixed())

    if nearest && String.jaro_distance(class, nearest) >= 0.85, do: {:meant, nearest}
  end

  defp example(class), do: ~s(class="#{class}")
end
