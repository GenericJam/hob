defmodule Hob.Window.Tree do
  @moduledoc """
  Makes of what `c:Hob.Window.render/1` returned the plain maps the native side takes.

  It is done as part of rendering, so that a tree with a mistake in it, such as an ID used twice,
  is treated like a `render/1` that raised.

  What a window can't do yet, and a control without the event it is for, is refused here by name
  (`Hob.Element.RefusedError`). It would look alive on the screen and do nothing.
  """

  alias Hob.Element
  alias Hob.Element.RefusedError
  alias Hob.Event.Tag

  # What the native side reads of each element. The controls of `Hob.UI` check their own.
  @events Map.new(Hob.Schema.components(), &{&1.tag, Keyword.values(&1.events)})
  @names Map.new(Enum.flat_map(Tag.names(), fn {on, name} -> [{on, name}, {name, name}] end))

  @doc """
  Anything but a `Hob.Element` is left alone. Raises for an element the native side can't show, or
  one that waits for an event that would never come.
  """
  @spec encode(term()) :: term()
  def encode(%Element{} = root), do: root |> name_events() |> Element.to_payload()
  def encode(tree), do: tree

  defp name_events(%Element{type: type, attrs: attrs, children: children} = element) do
    refuse_picture!(element)
    for {name, value} when value != nil <- attrs, do: check_event!(name, type)
    element = %{element | attrs: Tag.put_names(attrs)}
    refuse_dead!(element)
    refuse_unnamed!(element)

    %{element | children: Enum.map(children, &name_events/1)}
  end

  defp name_events(text), do: text

  # ── Events ────────────────────────────────────────────────────────────────

  defp check_event!(name, type) do
    case {@names, @events} do
      {%{^name => event}, %{^type => events}} ->
        unless event in events, do: raise(RefusedError.never_sent(name, type))

      {%{^name => _event}, _events} ->
        :ok

      _other ->
        if Tag.event?(name), do: raise(RefusedError.not_heard(name, type))
    end
  end

  # These do nothing without an event, and may be written without it.
  defp refuse_dead!(%Element{type: :ui_dropdown_menu, attrs: attrs, children: children}) do
    if attrs[:"phx-select"] == nil and Enum.any?(children, &enabled_item?/1) do
      raise RefusedError,
            "an item of a ui_dropdown_menu that has no on_select: choosing it would do nothing; " <>
              "give the menu one, or disable the item"
    end
  end

  defp refuse_dead!(%Element{type: :ui_drop_target}) do
    raise RefusedError, "a ui_drop_target: a Hob.Window doesn't hear of phx-drop yet"
  end

  defp refuse_dead!(%Element{type: type, attrs: attrs}) do
    cond do
      attrs[:drag_id] != nil ->
        raise RefusedError,
              "drag_id on a #{type}: a Hob.Window doesn't hear of phx-item-drop yet, so it " <>
                "could be dropped nowhere"

      type == :ui_button and attrs[:clipboard_text] != nil ->
        raise RefusedError,
              "clipboard_text on a ui_button: it is copied with phx-clipboard-write, which a " <>
                "Hob.Window doesn't hear of yet"

      type == :ui_input and dead_enter?(attrs) ->
        raise RefusedError,
              "multiline on a ui_input that has no on_submit: Enter would do nothing; give it " <>
                "one, or submit_policy=\"newline\""

      true ->
        :ok
    end
  end

  defp enabled_item?(%Element{type: :ui_dropdown_menu_item, attrs: attrs}),
    do: attrs[:disabled] != true

  defp enabled_item?(_trigger), do: false

  # A field without line breaks is like a single-line one, where nobody expects more of Enter.
  defp dead_enter?(attrs) do
    attrs[:"phx-submit"] == nil and attrs[:multiline] == true and attrs[:newlines] != false and
      attrs[:submit_policy] != "newline"
  end

  # The native side follows these by the element's ID.
  @followed_by_id [on_pointer: :"phx-pointer", on_bounds: :"phx-bounds-change"]

  defp refuse_unnamed!(%Element{type: type, attrs: attrs}) do
    for {on, name} <- @followed_by_id, attrs[name] != nil, attrs[:id] in [nil, ""] do
      raise RefusedError, "#{on} on a #{type} without an id; give the element one"
    end
  end

  # ── Pictures ──────────────────────────────────────────────────────────────

  defp refuse_picture!(%Element{type: type, attrs: attrs}) do
    for {name, %Hob.ResourceRef{}} <- attrs do
      raise RefusedError,
            "#{name} on a #{type}: a Hob.Window can't show a Hob.ResourceRef yet, only a Hob.Raster"
    end
  end
end
