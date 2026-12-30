Code.require_file("../support/generators.ex", __DIR__)

defmodule GPUI.TailwindPropertyTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias GPUI.Tailwind
  alias GPUI.TestSupport.Generators

  @plain ~w(flex grid hidden relative flex-col items-center justify-between truncate border
            rounded-lg text-white text-xl bg-red-500 bg-red-500/50 leading-tight top-auto group)
  @prefixes ~w(w- h- size- min-w- max-h- basis- p- px- mt- gap- gap-x- top- inset-x- -top- -inset-
               -left- bg- text- border- rounded- leading- opacity- group/)
  @variants ["", "", "", "hover:", "focus-visible:", "group-hover:", "group-active/row:", "sm:"]

  property "every class either sets a style the display can draw or is reported as written" do
    check all class <- class() do
      case Tailwind.normalize(class) do
        %{style: [], unknown: unknown} -> assert unknown == [class]
        %{style: style, unknown: unknown} -> assert {unknown, undrawable(style)} == {[], []}
      end
    end
  end

  property "a class list gives what its parts give one after the other" do
    check all left <- list_of(plain_class(), max_length: 4),
              right <- list_of(plain_class(), max_length: 4),
              space <- member_of([" ", "\n  ", "\t"]) do
      first = Tailwind.normalize(left)
      second = Tailwind.normalize(Enum.join(right, space))

      assert Tailwind.normalize(left ++ right) == %{
               style: Keyword.drop(first.style, Keyword.keys(second.style)) ++ second.style,
               unknown: first.unknown ++ second.unknown
             }
    end
  end

  test "a length too large for the display is an unknown class" do
    for class <-
          ~w(w-1e308 size-1e308 gap-1e308 hover:p-1e308 w-1e308/1e-300 gap-1e39 w-[1e300px]) ++
            ~w(-top-1e39 h-[1e300%] text-[1e39px] leading-[1e39px] rounded-[1e39px]) do
      assert Tailwind.normalize(class) == %{style: [], unknown: [class]}
    end
  end

  test "a sign isn't a hexadecimal digit" do
    for class <- ["bg-[#-12345]", "bg-[#+12345]", "text-[#-1234567]"] do
      assert Tailwind.normalize(class) == %{style: [], unknown: [class]}
    end
  end

  test "an unsupported negative position is reported as written" do
    for class <- ["-top-foo", "-inset-x-foo", "-left-full"] do
      assert Tailwind.normalize(class) == %{style: [], unknown: [class]}
    end
  end

  # One class: no white space, not empty. Often near what is supported, else any bytes.
  defp class do
    gen all variant <- member_of(@variants), class <- plain_class() do
      variant <> class
    end
  end

  defp plain_class do
    [
      {2, member_of(@plain)},
      {6, map({member_of(@prefixes), value()}, fn {prefix, value} -> prefix <> value end)},
      {2, Generators.any_string()}
    ]
    |> frequency()
    |> map(&String.replace(&1, ~r/\s/, ""))
    |> filter(&(&1 != ""))
  end

  defp value do
    hex = string([?0..?9, ?a..?f, ?A..?F, ?+, ?-], min_length: 3, max_length: 8)

    one_of([
      member_of(~w(full auto lg none row red-500 red-500/101 foo)),
      number(),
      map({number(), number()}, fn {numerator, denominator} -> "#{numerator}/#{denominator}" end),
      map({number(), member_of(["px", "%", "", "em"])}, fn {n, unit} -> "[#{n}#{unit}]" end),
      map(hex, &"[##{&1}]"),
      Generators.any_string()
    ])
  end

  defp number do
    one_of([
      map(integer(-3..120), &Integer.to_string/1),
      map(float(), &Float.to_string/1),
      map({integer(1..9), integer(-330..330)}, fn {digit, exponent} -> "#{digit}e#{exponent}" end)
    ])
  end

  # The largest length the native code can hold, a 32-bit float.
  @max_length (2 - 2 ** -23) * 2 ** 127

  # The style values out of the range their type has.
  defp undrawable(style) do
    Enum.reject(style, fn
      {:states, states} -> Enum.all?(states, fn {_state, paint} -> undrawable(paint) == [] end)
      {_key, {:rgb, rgb}} -> rgb in 0..0xFFFFFF
      {_key, {:rgba, rgba}} -> rgba in 0..0xFFFFFFFF
      {:opacity, opacity} -> opacity >= 0 and opacity <= 1
      {_key, {unit, number}} -> unit in [:px, :fraction] and abs(number) <= @max_length
      {_key, value} -> is_atom(value) or is_float(value) or is_binary(value)
    end)
  end
end
