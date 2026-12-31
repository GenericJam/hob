defmodule Hob.Element.RefusedError do
  @moduledoc """
  An element that waits for an event that never comes, or that can't do yet what it seems to.

  The message holds names from the template, of elements and attributes, and never a value. So the
  log of a `Hob.Window` shows it, which withholds the message of nearly every other exception.
  """

  defexception [:message]

  @type name :: atom() | String.t()

  @doc "`element` has no event `name`, an attribute such as `on_click`."
  @spec never_sent(name(), name()) :: Exception.t()
  def never_sent(name, element),
    do: exception("#{name} on a #{element}: that element never sends it")

  @doc "No `Hob.Window` hears of the event `name` yet."
  @spec not_heard(name(), name()) :: Exception.t()
  def not_heard(name, element),
    do: exception("#{name} on a #{element}: a Hob.Window hears of on_click and on_change only")

  @doc "`element` was given without the event `name`, which it needs."
  @spec required(name(), atom()) :: Exception.t()
  def required(element, name) do
    in_a_window =
      case List.keyfind(Hob.Event.Tag.names(), name, 1) do
        {on, _name} -> "or #{on} in a Hob.Window"
        nil -> "which a Hob.Window doesn't hear of yet"
      end

    exception("#{element} requires #{name}, #{in_a_window}")
  end
end
