defmodule Hob.Window.Shortcuts do
  @moduledoc """
  Reads what `c:Hob.Window.shortcuts/1` returned.

  As with menus (`Hob.Menu.normalize/2`), a mistake costs one shortcut and never the window: what
  can't work is left out, and the problem is told by its place and kind, for the log.
  """

  alias Hob.Menu.Shortcut

  @typedoc "One shortcut as a frame has it, spelled as in the normal form of a menu."
  @type shortcut :: %{
          key: String.t(),
          tag: term(),
          priority: Hob.Command.priority(),
          repeat: boolean(),
          in_dialog: boolean()
        }

  @type problem :: {path :: [non_neg_integer()], kind :: atom()}

  @kinds [
    not_a_list: "It must return a proper list.",
    not_a_shortcut:
      "A shortcut must be {key, tag} or {key, tag, options}, and nil is no tag; it is left out.",
    bad_key: "The key must be a string, or one for each system; the shortcut is left out.",
    bad_shortcut: "The key is not written as it must be; the shortcut is left out.",
    shortcut_of_system: "The system itself acts on this key; the shortcut is left out.",
    shortcut_one_key:
      "The key has primary and ctrl, which are one on this system; the shortcut is left out.",
    shortcut_types: "The key types a character on a Mac; the shortcut is left out.",
    shortcut_altgr:
      "The key is Ctrl+Alt with a character, which types a sign on many keyboards; the shortcut stays.",
    shortcut_taken:
      "A menu item has this key, or a shortcut before this one; the shortcut is left out.",
    bad_options:
      "The options must be a keyword list of :priority, :repeat and :in_dialog; they are ignored.",
    bad_priority: "The option priority: must be :control or :window; it is :control.",
    bad_repeat: "The option repeat: must be true or false; the key's default is used.",
    bad_in_dialog: "The option in_dialog: must be true or false; it is false."
  ]

  @doc "What a kind of problem means, in one sentence for a log. `nil` for any other atom."
  @spec explain(atom()) :: String.t() | nil
  def explain(kind), do: @kinds[kind]

  @doc """
  The shortcuts of a window that has `menus`, in their normal form, and what was wrong. A menu
  item keeps a key that both ask for.
  """
  @spec normalize(term(), [map()], Hob.Menu.system()) :: {[shortcut()], [problem()]}
  def normalize(described, menus, system \\ Shortcut.this_system()) do
    if is_list(described) and not List.improper?(described),
      do: read(described, menus, system),
      else: {[], [{[], :not_a_list}]}
  end

  defp read(described, menus, system) do
    {found, {_taken, problems}} =
      described
      |> Enum.with_index()
      |> Enum.flat_map_reduce({MapSet.new(Hob.Menu.keys(menus)), []}, fn {entry, index}, acc ->
        read_one(entry, index, acc, system)
      end)

    {found, Enum.reverse(problems)}
  end

  defp read_one(entry, index, {taken, problems}, system) do
    with {:ok, keys, tag, options} <- parts(entry),
         {:ok, key} <- key(keys, system),
         {:ok, key} <- free(key, taken) do
      {options, wrong} = options(options)
      warning = for {kind, _reason} <- List.wrap(Shortcut.warning(key, system)), do: kind
      wrong = Enum.map(warning ++ wrong, &{[index], &1})

      shortcut = %{
        key: key,
        tag: tag,
        priority: options.priority,
        repeat: repeat?(key, options),
        in_dialog: options.in_dialog
      }

      {[shortcut], {MapSet.put(taken, key), wrong ++ problems}}
    else
      :none -> {[], {taken, problems}}
      {:problem, kind} -> {[], {taken, [{[index], kind} | problems]}}
    end
  end

  defp parts({keys, tag}), do: parts({keys, tag, []})
  defp parts({keys, tag, options}) when tag != nil, do: {:ok, keys, tag, options}
  defp parts(_other), do: {:problem, :not_a_shortcut}

  # A system the list leaves out has no shortcut, which is no mistake.
  defp key([_ | _] = keys, system) do
    if Keyword.keyword?(keys),
      do: keys |> Keyword.get(system, keys[:other]) |> key_there(system),
      else: {:problem, :bad_key}
  end

  defp key(key, system) when is_binary(key), do: key_there(key, system)
  defp key(_other, _system), do: {:problem, :bad_key}

  defp key_there(nil, _system), do: :none

  defp key_there(key, system) when is_binary(key) do
    with :ok <- Shortcut.check(key),
         key = Shortcut.for_system(key, system),
         nil <- unusable(key, system) do
      {:ok, key}
    else
      {:error, _reason} -> {:problem, :bad_shortcut}
      kind -> {:problem, kind}
    end
  end

  defp key_there(_other, _system), do: {:problem, :bad_key}

  # The keys that edit text are free where no text field has the focus, and a field that has it
  # keeps them.
  defp unusable(key, system) do
    case Shortcut.problem(key, nil, system) do
      nil -> nil
      {:shortcut_edits_text, _reason} -> nil
      {kind, _reason} -> kind
    end
  end

  defp free(key, taken),
    do: if(key in taken, do: {:problem, :shortcut_taken}, else: {:ok, key})

  defp options(options) do
    if Keyword.keyword?(options) and
         Keyword.keys(options) -- [:priority, :repeat, :in_dialog] == [] do
      {priority, bad_priority} =
        one_of(options[:priority], [:control, :window], :control, :bad_priority)

      {repeat, bad_repeat} = one_of(options[:repeat], [true, false], nil, :bad_repeat)

      {in_dialog, bad_in_dialog} =
        one_of(options[:in_dialog], [true, false], false, :bad_in_dialog)

      {%{priority: priority, repeat: repeat, in_dialog: in_dialog},
       bad_in_dialog ++ bad_repeat ++ bad_priority}
    else
      {%{priority: :control, repeat: nil, in_dialog: false}, [:bad_options]}
    end
  end

  defp one_of(nil, _allowed, default, _kind), do: {default, []}

  defp one_of(value, allowed, default, kind),
    do: if(value in allowed, do: {value, []}, else: {default, [kind]})

  defp repeat?(key, %{repeat: repeat}),
    do: Hob.Command.repeat?(%Hob.Command{id: "", shortcut: key, repeat: repeat})
end
