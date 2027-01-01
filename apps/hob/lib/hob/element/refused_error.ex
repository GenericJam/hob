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

  @doc "`name` is how a `Hob.View` writes the event, such as `phx-click`."
  @spec older(atom(), name()) :: Exception.t()
  def older(name, element) do
    on = Hob.Event.Tag.attribute(name)
    exception("#{name} on a #{element}: in a Hob.Window write #{on}={...}")
  end

  @doc "There is no event `name`."
  @spec not_heard(name(), name()) :: Exception.t()
  def not_heard(name, element),
    do: exception("#{name} on a #{element}: a Hob.Window has no event of that name")

  @doc "`element` was given without the event `name`, which it needs."
  @spec required(name(), atom()) :: Exception.t()
  def required(element, name) do
    on = Hob.Event.Tag.attribute(name)
    exception("#{element} requires #{name}, or #{on} in a Hob.Window")
  end
end
