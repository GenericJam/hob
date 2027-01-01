defmodule Hob.Inspector.WindowMenus do
  @moduledoc "The menus of a `Hob.Window` for `Hob.Inspector`: what is in them, and what a path chooses."

  @doc """
  Each menu's `name` and `items`: `label`, `command` (the tag, as code), `shortcut`, `checked` and
  `disabled`, or `label`, `disabled` and `items` of a menu in it.
  """
  @spec describe([Hob.Menu.normal_menu()]) :: [map()]
  def describe(menus),
    do: for(%{label: name, items: items} <- menus, do: %{name: name, items: items(items)})

  defp items(entries) do
    Enum.flat_map(entries, fn
      %{kind: :item} = item ->
        [
          %{
            label: item.label,
            command: inspect(item.tag),
            shortcut: item.key,
            checked: item.checked,
            disabled: item.disabled
          }
        ]

      %{kind: :submenu} = menu ->
        [%{label: menu.label, disabled: menu.disabled, items: items(menu.items)}]

      _separator_or_services ->
        []
    end)
  end

  @doc "The item at a path of labels, in any case, if a person can choose it."
  @spec find([map()], [String.t()]) :: {:ok, Hob.Menu.normal_entry()} | {:error, String.t()}
  def find(entries, [label | rest]) do
    named = for %{label: _label} = entry <- entries, do: entry
    entry = Enum.find(named, &(String.downcase(&1.label) == String.downcase(label)))

    case {entry, rest} do
      {nil, _rest} ->
        {:error, "no #{inspect(label)}; there is: #{Enum.map_join(named, ", ", & &1.label)}"}

      {%{disabled: true}, _rest} ->
        {:error, "#{inspect(label)} is disabled"}

      {%{kind: :item}, []} ->
        {:ok, entry}

      {%{items: items}, [_ | _]} ->
        find(items, rest)

      {%{items: items}, []} ->
        {:error,
         "#{inspect(label)} is a menu; in it: #{items |> items() |> Enum.map_join(", ", & &1.label)}"}

      {_item, _rest} ->
        {:error, "#{inspect(label)} is an item, with nothing in it"}
    end
  end
end
