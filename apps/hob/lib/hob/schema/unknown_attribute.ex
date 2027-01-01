defmodule Hob.Schema.UnknownAttribute do
  @moduledoc "What to say about an attribute that a tag or a control doesn't have."

  @doc """
  The message. `called` is how the tag or control is written, as in `<div>`, and `known` the names it has.
  `others` are its like, with theirs.
  """
  @spec message(String.t(), String.t(), Enumerable.t(String.t()), [
          {String.t(), Enumerable.t(String.t())}
        ]) :: String.t()
  def message(name, called, known, others)

  def message("data-" <> _rest = name, _called, _known, _others) do
    "hob has no #{name}: nothing reads data-* attributes. A test finds an element by its id"
  end

  def message("aria-" <> _rest = name, _called, _known, others) do
    "hob has no #{name}. In place of aria-* #{accessible(others)}"
  end

  def message("phx-value-" <> rest = name, _called, _known, _others) do
    assign = String.replace(rest, "-", "_")

    "hob has no #{name}. Put the value in the event: on_click={{:open, @#{assign}}} in a " <>
      ~s(Hob.Window, phx-click={"open:\#{@#{assign}}"} in a Hob.View)
  end

  # What a component gets between its tags is in `@children`, so it is often written here.
  def message("children", called, _known, _others) do
    "a #{called} has no attribute children. Put {@children} between the tags"
  end

  def message(name, called, known, others) do
    elsewhere = with_name(others, name)

    cond do
      elsewhere != "" ->
        "a #{called} has no #{name}. It is on: #{elsewhere}"

      nearest = Hob.Nearest.find(name, known) ->
        "a #{called} has no #{name}; did you mean #{nearest}?"

      true ->
        "a #{called} has no #{name}. It has #{known |> Enum.sort() |> Enum.join(", ")}"
    end
  end

  defp accessible(others) do
    names =
      for {_called, names} <- others,
          "accessibility_" <> _rest = name <- names,
          uniq: true,
          do: name

    case Enum.sort(names) do
      [] ->
        "a control has its label"

      [name] ->
        "there is #{name}, on #{with_name(others, name)}"

      _several ->
        "there are accessibility_role, accessibility_label, accessibility_description and others, on #{with_name(others, "accessibility_label")}"
    end
  end

  defp with_name(others, name) do
    for({called, names} <- others, name in names, do: called) |> Enum.sort() |> Enum.join(", ")
  end
end
