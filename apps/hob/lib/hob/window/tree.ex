defmodule Hob.Window.Tree do
  @moduledoc """
  Makes of what `c:Hob.Window.render/1` returned the plain maps the native side takes.

  It is done as part of rendering, so that a tree with a mistake in it, such as an ID used twice,
  is treated like a `render/1` that raised.
  """

  alias Hob.Element
  alias Hob.Event.Tag

  defmodule EventError do
    @moduledoc """
    An element waits for an event that would never come. It holds names from the template only, so
    the log may show it whole.
    """
    defexception [:event, :element, :problem]

    @impl true
    def message(%{event: event, element: element, problem: :not_in_hob_native}) do
      "#{event} on a #{element}: a Hob.Window hears of on_click and on_change only"
    end

    def message(%{event: event, element: element, problem: :not_of_this_element}),
      do: "#{event} on a #{element}: that element never sends it"
  end

  # What the native side reads of each element. The controls of `Hob.UI` check their own.
  @events Map.new(Hob.Schema.components(), &{&1.tag, Keyword.values(&1.events)})
  @names %{
    on_click: :"phx-click",
    on_change: :"phx-change",
    "phx-click": :"phx-click",
    "phx-change": :"phx-change"
  }

  @doc """
  Anything but a `Hob.Element` is left alone. Raises for an element the native side can't show, or
  one that waits for an event that would never come.
  """
  @spec encode(term()) :: term()
  def encode(%Element{} = root), do: root |> name_events() |> Element.to_payload()
  def encode(tree), do: tree

  defp name_events(%Element{type: type, attrs: attrs, children: children} = element) do
    for {name, value} when value != nil <- attrs, do: check_event!(name, type)

    %{element | attrs: Tag.put_names(attrs), children: Enum.map(children, &name_events/1)}
  end

  defp name_events(text), do: text

  defp check_event!(name, type) do
    case {@names, @events} do
      {%{^name => event}, %{^type => events}} ->
        unless event in events, do: raise(EventError, error(name, type, :not_of_this_element))

      {%{^name => _event}, _events} ->
        :ok

      _other ->
        if event?(Atom.to_string(name)),
          do: raise(EventError, error(name, type, :not_in_hob_native))
    end
  end

  defp error(event, element, problem), do: [event: event, element: element, problem: problem]

  defp event?("phx-" <> _event), do: true
  defp event?("on_" <> _event), do: true
  defp event?(_attribute), do: false
end
