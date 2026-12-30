defmodule Hob.Menu.Mnemonic do
  @moduledoc """
  The letters that choose menu entries with Alt on Windows and Linux. A Mac has none.

  A label is never read for them: `&` is an ordinary character, because labels hold file names and
  other text from outside. An author asks for a letter with the option `:letter`, and every other
  entry gets a free one from its label. The normal form has the letter and its byte offset beside
  the label.

  A letter that no key types by itself (kana, kanji, hangul, full width, ligatures) can't be one. So a
  Japanese entry has none unless its author asks for a Latin one, which is then added in brackets,
  as Japanese programs do: `"開く…"` with `letter: "o"` is shown as `"開く(O)…"`.
  """

  @doc "The lowercase form of a `letter` an author may ask for."
  @spec read(term()) :: {:ok, String.t()} | :error
  def read(letter) do
    with true <- is_binary(letter),
         [_one] <- String.graphemes(letter),
         {_class, folded} <- fold(letter) do
      {:ok, folded}
    else
      _other -> :error
    end
  end

  @doc """
  Replaces the `:letter` asked for by the letter each entry has, and drops `:at`. `taken` are letters the menu bar
  can't use. Of two entries that ask for the same one, the first has it.
  """
  @spec assign([map()], Hob.Menu.system(), [String.t()]) :: {[map()], [Hob.Menu.Problem.t()]}
  def assign(menus, :macos, _taken), do: {Enum.map(menus, &without_letters/1), []}

  def assign(menus, _system, taken),
    do: assign_scope(menus, "the menu bar", Map.new(taken, &{&1, :shortcut}))

  defp without_letters(%{kind: :separator} = separator), do: separator

  defp without_letters(%{items: items} = entry),
    do: put_letter(%{entry | items: Enum.map(items, &without_letters/1)}, entry.label, nil)

  defp without_letters(entry), do: put_letter(entry, entry.label, nil)

  # Letters that were asked for are set aside first: an entry above must not take one.
  defp assign_scope(entries, scope, taken) do
    {entries, {taken, problems}} =
      Enum.map_reduce(entries, {taken, []}, &reserve(&1, &2, scope))

    {entries, {_taken, problems}} =
      Enum.map_reduce(entries, {taken, problems}, fn
        %{kind: :separator} = separator, acc ->
          {separator, acc}

        entry, {taken, problems} ->
          {entry, inner} = assign_items(entry, scope)
          {entry, taken} = give_letter(entry, taken)
          {entry, {taken, Enum.reverse(inner, problems)}}
      end)

    {entries, Enum.reverse(problems)}
  end

  defp assign_items(%{items: items} = entry, scope) do
    scope = if entry.kind == :menu, do: entry.label, else: "#{scope} > #{entry.label}"
    {items, problems} = assign_scope(items, scope, %{})
    {%{entry | items: items}, problems}
  end

  defp assign_items(entry, _scope), do: {entry, []}

  defp reserve(%{letter: letter, label: label} = entry, {taken, problems}, scope)
       when letter != nil do
    case taken do
      %{^letter => :shortcut} ->
        problem =
          {entry.at, :letter_is_shortcut,
           "#{inspect(label)} in #{scope} would open with Alt+#{letter}, which is also an item's " <>
             "shortcut; give the menu another letter: or the item another key:"}

        {%{entry | letter: nil}, {taken, [problem | problems]}}

      %{^letter => other} ->
        problem =
          {entry.at, :letter_taken,
           "#{inspect(other)} and #{inspect(label)} in #{scope} both ask for the letter " <>
             "#{inspect(letter)}; give one of them another"}

        {%{entry | letter: nil}, {taken, [problem | problems]}}

      _free ->
        {entry, {Map.put(taken, letter, label), problems}}
    end
  end

  defp reserve(entry, acc, _scope), do: {entry, acc}

  defp give_letter(%{letter: nil, label: label} = entry, taken) do
    free =
      for {_rank, {letter, _at}} = found <- letters(label),
          not is_map_key(taken, letter),
          do: found

    case Enum.min(free, fn -> nil end) do
      nil ->
        {put_letter(entry, label, nil), taken}

      {_rank, {letter, _at} = found} ->
        {put_letter(entry, label, found), Map.put(taken, letter, label)}
    end
  end

  defp give_letter(%{letter: letter, label: label} = entry, taken) do
    here = for {_rank, {^letter, _at}} = found <- letters(label), do: found

    case Enum.min(here, fn -> nil end) do
      nil ->
        {label, at} = add_letter(label, letter)
        {put_letter(entry, label, {letter, at}), taken}

      {_rank, found} ->
        {put_letter(entry, label, found), taken}
    end
  end

  defp put_letter(entry, label, found) do
    {letter, at} = found || {nil, nil}

    entry
    |> Map.drop([:letter, :at])
    |> Map.merge(%{label: label, mnemonic: letter, mnemonic_at: at})
  end

  # Before the dots that say a window follows.
  defp add_letter(label, letter) do
    dots = Enum.find(["…", "...", ""], &String.ends_with?(label, &1))
    text = binary_part(label, 0, byte_size(label) - byte_size(dots))
    capital = String.upcase(letter)
    # "ß" becomes "SS", which is no longer the letter.
    shown = if String.downcase(capital) == letter, do: capital, else: letter
    {"#{text}(#{shown})#{dots}", byte_size(text) + 1}
  end

  # Each letter in `label` with its place, best first by rank: the start of a word before the
  # inside of one. Accented Latin and Greek letters come last, because many keyboards need two
  # presses for them.
  defp letters(label) do
    {found, _at, _previous} =
      label
      |> String.graphemes()
      |> Enum.reduce({[], 0, nil}, fn grapheme, {found, at, previous} ->
        folded = fold(grapheme)
        next_at = at + byte_size(grapheme)

        case folded do
          {class, letter} ->
            rank = {class == :accented, previous != nil, at}
            {[{rank, {letter, at}} | found], next_at, folded}

          nil ->
            {found, next_at, nil}
        end
      end)

    found
  end

  defp fold(<<char>>) when char in ?a..?z or char in ?0..?9, do: {:plain, <<char>>}
  defp fold(<<char>>) when char in ?A..?Z, do: {:plain, <<char + 32>>}
  defp fold(<<_char>>), do: nil

  defp fold(grapheme) do
    # "e" with a combining accent is the same key press as "é".
    folded = grapheme |> String.normalize(:nfc) |> String.downcase()

    cond do
      not String.match?(folded, ~r/^[\p{L}\p{Nd}]$/u) or
          String.match?(
            folded,
            ~r/[\p{Han}\p{Hiragana}\p{Katakana}\p{Hangul}\p{Bopomofo}\p{Lm}\x{FF00}-\x{FFEF}\x{FB00}-\x{FB06}\x{1D400}-\x{1D7FF}]/u
          ) ->
        nil

      String.match?(folded, ~r/\p{Latin}/u) or
          (String.match?(folded, ~r/\p{Greek}/u) and String.normalize(folded, :nfd) != folded) ->
        {:accented, folded}

      true ->
        {:plain, folded}
    end
  end
end
