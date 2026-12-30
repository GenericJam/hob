defmodule Hob.History.Assigns do
  @moduledoc """
  Named back-and-forward histories stored in a window's assigns map.

  Each pane or tab in a window can keep its own independent `Hob.History` under one shared
  assign key (`:hob_histories`).

  Things that may surprise you:

  - Every function takes a plain `assigns` map rather than a socket struct, so the same calls
    work in `handle_info/2` (`%{socket | assigns: ...}`), `render/1`, and `menus/1` without
    depending on a window struct definition.
  - Reading or updating an unknown history name raises `KeyError` so typos fail loudly; use
    `get/2` or `fetch/2` when a history may not have been registered yet.
  - Names can be any term (for example `:left`, `:right`, or `{:pane, id}`), so dynamic panes
    never need to convert user input into atoms.
  """

  alias Hob.History

  @key :hob_histories

  @typedoc "A window's assigns map, optionally carrying `:hob_histories`."
  @type assigns :: map()

  @typedoc "Identifier for one history within a window, such as `:main` or `:left`."
  @type name :: term()

  @doc "Creates or resets the history named `name`, starting at `place`."
  @spec put(assigns(), name(), History.place(), keyword()) :: assigns()
  def put(assigns, name, place, opts \\ []) when is_map(assigns) do
    histories = assigns |> Map.get(@key, %{}) |> Map.put(name, History.new(place, opts))
    Map.put(assigns, @key, histories)
  end

  @doc "Fetches the history struct named `name`, returning `{:ok, history}` or `:error`."
  @spec fetch(assigns(), name()) :: {:ok, History.t()} | :error
  def fetch(assigns, name) when is_map(assigns) do
    assigns |> Map.get(@key, %{}) |> Map.fetch(name)
  end

  @doc "Returns the history struct named `name`, or `nil` if absent."
  @spec get(assigns(), name()) :: History.t() | nil
  def get(assigns, name) when is_map(assigns) do
    assigns |> Map.get(@key, %{}) |> Map.get(name)
  end

  @doc "Removes the history named `name` if present."
  @spec delete(assigns(), name()) :: assigns()
  def delete(assigns, name) when is_map(assigns) do
    case Map.fetch(assigns, @key) do
      {:ok, histories} -> Map.put(assigns, @key, Map.delete(histories, name))
      :error -> assigns
    end
  end

  @doc "Returns the names of all histories stored in `assigns`."
  @spec names(assigns()) :: [name()]
  def names(assigns) when is_map(assigns) do
    assigns |> Map.get(@key, %{}) |> Map.keys()
  end

  @doc "Moves the history named `name` to `place`."
  @spec go(assigns(), name(), History.place()) :: assigns()
  def go(assigns, name, place) when is_map(assigns),
    do: update_history(assigns, name, &History.go(&1, place))

  @doc "Steps the history named `name` one place back."
  @spec back(assigns(), name()) :: assigns()
  def back(assigns, name) when is_map(assigns),
    do: update_history(assigns, name, &History.back/1)

  @doc "Steps the history named `name` one place forward."
  @spec forward(assigns(), name()) :: assigns()
  def forward(assigns, name) when is_map(assigns),
    do: update_history(assigns, name, &History.forward/1)

  @doc "Jumps `steps` forward (positive) or back (negative) in the history named `name`."
  @spec jump(assigns(), name(), integer()) :: assigns()
  def jump(assigns, name, steps) when is_map(assigns),
    do: update_history(assigns, name, &History.jump(&1, steps))

  @doc "Replaces the current place in the history named `name`."
  @spec replace(assigns(), name(), History.place()) :: assigns()
  def replace(assigns, name, place) when is_map(assigns),
    do: update_history(assigns, name, &History.replace(&1, place))

  @doc "Removes every entry equal (`===`) to `place` from the history named `name`."
  @spec remove(assigns(), name(), History.place()) :: assigns()
  def remove(assigns, name, place) when is_map(assigns),
    do: update_history(assigns, name, &History.remove(&1, place))

  @doc "Removes entries matching `fun` from the history named `name`."
  @spec reject(assigns(), name(), (History.place() -> as_boolean(term()))) :: assigns()
  def reject(assigns, name, fun) when is_map(assigns),
    do: update_history(assigns, name, &History.reject(&1, fun))

  @doc "Returns the current place for the history named `name`, or `nil` when empty."
  @spec current(assigns(), name()) :: History.place() | nil
  def current(assigns, name) when is_map(assigns),
    do: assigns |> read_history(name) |> History.current()

  @doc "Returns `true` if all entries were removed from the history named `name`."
  @spec empty?(assigns(), name()) :: boolean()
  def empty?(assigns, name) when is_map(assigns),
    do: assigns |> read_history(name) |> History.empty?()

  @doc "Returns the number of stored entries in the history named `name`."
  @spec size(assigns(), name()) :: non_neg_integer()
  def size(assigns, name) when is_map(assigns),
    do: assigns |> read_history(name) |> History.size()

  @doc "Returns `true` if the history named `name` can step back."
  @spec back?(assigns(), name()) :: boolean()
  def back?(assigns, name) when is_map(assigns),
    do: assigns |> read_history(name) |> History.back?()

  @doc "Returns `true` if the history named `name` can step forward."
  @spec forward?(assigns(), name()) :: boolean()
  def forward?(assigns, name) when is_map(assigns),
    do: assigns |> read_history(name) |> History.forward?()

  @doc "Returns `:back` or `:forward` entries for the history named `name`, nearest first."
  @spec entries(assigns(), name(), History.direction()) :: [History.place()]
  def entries(assigns, name, direction) when is_map(assigns),
    do: assigns |> read_history(name) |> History.entries(direction)

  defp read_history(assigns, name) do
    assigns |> Map.get(@key, %{}) |> Map.fetch!(name)
  end

  defp update_history(assigns, name, fun) do
    histories = Map.get(assigns, @key, %{})
    updated = histories |> Map.fetch!(name) |> fun.()
    Map.put(assigns, @key, Map.put(histories, name, updated))
  end
end
