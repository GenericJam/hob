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
    {~w(grid-cols grid-rows), ~s(a grid takes a number, as in class="grid grid-cols-3")},
    {~w(col-span row-span), ~s(it takes a number, or full, as in class="col-span-2")},
    {~w(col row grid-flow auto-cols auto-rows),
     ~s(things stand in a grid in their order, and take more of it with class="col-span-2")},
    {~w(z), "what has to lie on top goes into a <layer>, with priority={...}"},
    {~w(fixed sticky), "what stays in its place goes beside what scrolls, or into a <layer>"},
    {~w(overflow-visible), ~s(leave it out: only class="overflow-hidden" cuts off)},
    {~w(divide), "put a <.separator /> of Hob.UI between"},
    {~w(justify-self), ~s(give it a parent of its own, as with class="flex justify-end")},
    {~w(aspect), ~s(it takes two sides, as in class="aspect-3/2")},
    {~w(place-items place-content), ~s(write class="flex items-center justify-center")},
    {~w(uppercase), "write String.upcase(...)"},
    {~w(lowercase), "write String.downcase(...)"},
    {~w(capitalize), "write String.capitalize(...)"},
    {~w(line-clamp), ~s(it takes a number of lines, as in class="line-clamp-2")},
    {~w(inline inline-block inline-flex),
     ~s(words run on in a <text>, and other things stand side by side in a class="flex")},
    {~w(w-screen), ~s(write class="w-full" on each element from the outermost)},
    {~w(h-screen min-h-screen), ~s(write class="h-full" on each element from the outermost)},
    {~w(w-fit h-fit size-fit),
     ~s(leave it out, and keep the parent from stretching it: class="items-start")},
    {~w(border-t border-b border-l border-r border-x border-y),
     ~s(a side takes a width, as in class="border-t-2", and all sides have one colour: class="border-gray-300")},
    {~w(border-solid), "leave it out: a border is solid"},
    {~w(ring), ~s(there is class="border border-blue-500")},
    {~w(shadow drop-shadow inset-shadow),
     ~s(there are class="shadow-2xs" to class="shadow-2xl", and class="shadow-none"; they have no colour of their own)},
    {~w(transition duration ease delay animate),
     "an element comes in with motion_request={...} and motion_from_opacity={...}"},
    {~w(backdrop-blur blur), "a <.frost> of Hob.UI blurs what is behind it"}
  ]

  @lengths ~w(w h size min-w max-w min-h max-h basis)
  @spacings ~w(p px py pt pr pb pl gap gap-x gap-y space-x space-y)
  @places ~w(m mx my mt mr mb ml inset inset-x inset-y top right bottom left)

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
      "border-<colour>, opacity-*, underline, line-through, no-underline, visible or invisible, " <>
      "setting #{properties}; an element follows one group per group state"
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
      {"rounded", _value} ->
        "it takes none, xs, sm, md, lg, xl to 4xl, full, or pixels, as in #{example("rounded-[10px]")}"

      {name, value} when name in ["text", "bg", "border"] ->
        color(name, value)

      {"opacity", _value} ->
        "it takes a percentage, as in #{example("opacity-50")}"

      {"leading", _value} ->
        ~s(it takes none to loose, steps of 4 pixels, as in class="leading-5", or pixels)

      {name, value} ->
        size(name, value)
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

  defp length(name, _value),
    do: "#{number(name)}, a part, as in #{example("#{name}-1/2")}, or #{example("#{name}-full")}"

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
  defp besides("border"), do: "a width in pixels, as in #{example("border-2")}, or "
  defp besides("bg"), do: ""

  # Names of Tailwind that hob has nothing for. What looks like them is something else.
  @others ~w(
    justify-stretch justify-normal justify-items whitespace-pre whitespace-break-spaces font-sans
    font-serif font-mono cursor-auto cursor-none cursor-wait cursor-help cursor-progress cursor-cell
    cursor-zoom cursor-all-scroll grow shrink overflow-clip content order self
  )

  # Nearer than for other names: many classes look alike, and have little to do with each other.
  defp nearest(class) do
    nearest = if not of_tailwind?(class, @others), do: Hob.Nearest.find(class, Tailwind.fixed())

    if nearest && String.jaro_distance(class, nearest) >= 0.85, do: {:meant, nearest}
  end

  defp example(class), do: ~s(class="#{class}")
end
