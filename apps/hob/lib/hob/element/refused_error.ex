defmodule Hob.Element.RefusedError do
  @moduledoc """
  An element that waits for an event that never comes, or that can't do yet what it seems to.

  The message holds names from the template, of elements and attributes, and never a value. So the
  log of a `Hob.Window` shows it, which withholds the message of every other exception.
  """

  defexception [:message]

  @type name :: atom() | String.t()

  @doc "`element` has no event `name`, an attribute such as `on_click`."
  @spec never_sent(name(), name()) :: Exception.t()
  def never_sent(name, element),
    do: exception("#{name} on a #{element}: that element never sends it")

  @doc "A `Hob.Window` hears of no event `name`, a wrong name or one that can't be told yet."
  @spec not_heard(name(), name()) :: Exception.t()
  def not_heard(name, element),
    do: exception("#{name} on a #{element}: a Hob.Window has no event of that name yet")

  @doc "`element` was given without the event `name`, which it needs."
  @spec required(name(), atom()) :: Exception.t()
  def required(element, name) do
    in_a_window =
      case Hob.Event.Tag.attribute(name) do
        nil -> "which a Hob.Window doesn't hear of yet"
        on -> "or #{on} in a Hob.Window"
      end

    exception("#{element} requires #{name}, #{in_a_window}")
  end
end
