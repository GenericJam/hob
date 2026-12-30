defmodule GPUI.TestSupport.Generators do
  @moduledoc false
  # StreamData generators for shapes more than one property test uses.

  use ExUnitProperties

  # One user-visible character each, of one or more code points and one or two UTF-16
  # units per code point, and characters that end a line somewhere.
  @clusters [
    "é",
    "e\u0301",
    "ñ\u0323",
    "中",
    "🎉",
    "👍🏽",
    "👩‍👩‍👧",
    "🇬🇧",
    "\u200d",
    "\t",
    "\n",
    "\r\n",
    "\r",
    "\u2028"
  ]

  @doc "Valid UTF-8 with emoji, combining characters and line breaks."
  def text do
    [{3, string(:printable, max_length: 6)}, {2, member_of(@clusters)}]
    |> frequency()
    |> list_of(max_length: 8)
    |> map(&Enum.join/1)
  end

  @doc "Text, or bytes that aren't UTF-8."
  def any_string, do: one_of([text(), binary(max_length: 40)])

  # Values with a meaning in Elixir that a peer can put anywhere: a struct may lack fields,
  # and a function that exists here decodes to itself (with three arguments, `put_in/3`
  # calls it).
  @structs [GPUI.Event, GPUI.Transfer.Event, GPUI.Transfer.Payload]

  @doc "Any term a peer can send: improper lists, partial structs and functions included."
  def wire_term do
    leaf =
      one_of([
        integer(),
        float(),
        member_of([nil, true, false, :text, :type, :value, :display_v1, ~D[2026-12-30]]),
        member_of([(&Map.put/3) | Enum.map(@structs, &%{__struct__: &1})]),
        any_string()
      ])

    # Many runs mean large sizes, and trees that take seconds to generate.
    leaf
    |> tree(fn child ->
      one_of([
        list_of(child, max_length: 3),
        nonempty_improper_list_of(child, integer()),
        map_of(child, child, max_length: 3),
        tuple({child, child})
      ])
    end)
    |> scale(&min(&1, 30))
  end

  @doc """
  An event of one of `types` as a display or a remote peer sends it: often valid, else with
  a field missing, replaced or added, or marked as a struct.
  """
  def event(types \\ GPUI.Event.routed_types() ++ lifecycle_types()) do
    gen all type <- member_of(types),
            value <- event_value(type),
            fields <-
              fixed_map(%{
                window_id: integer(1..3),
                event: string(:alphanumeric, min_length: 1, max_length: 12)
              }),
            event =
              fields
              |> Map.put(:type, type)
              |> then(&if(type in lifecycle_types(), do: Map.delete(&1, :event), else: &1))
              |> then(&if(value == :none, do: &1, else: Map.put(&1, :value, value))),
            event <- frequency([{4, constant(event)}, {1, damaged(event)}]) do
      event
    end
  end

  @doc "`map` with one field dropped, replaced or added, or marked as a struct it may not be."
  def damaged(map) do
    one_of([
      map(member_of(Map.keys(map)), &Map.delete(map, &1)),
      map(member_of(@structs), &Map.put(map, :__struct__, &1)),
      gen all key <- member_of([:bogus, "text" | Map.keys(map)]), value <- wire_term() do
        Map.put(map, key, value)
      end
    ])
  end

  defp lifecycle_types do
    [
      :window_close_request,
      :window_focus,
      :window_blur,
      :window_closed,
      :window_appearance,
      :window_state,
      :ui_scale
    ]
  end

  defp event_value(type) do
    frequency([
      {6, bind(valid_value(type), &maybe_damaged/1)},
      {1, wire_term()}
    ])
  end

  defp maybe_damaged(value) when is_map(value) and map_size(value) > 0,
    do: frequency([{3, constant(value)}, {1, damaged(value)}])

  defp maybe_damaged(value), do: constant(value)

  defp valid_value(type) when type in [:drag_enter, :drop], do: transfer(payload())
  defp valid_value(type) when type in [:drag_move, :drag_leave], do: transfer(constant(nil))
  defp valid_value(:clipboard), do: payload()

  defp valid_value(:file_read) do
    one_of([
      fixed_map(%{operation_id: integer(0..9), status: constant(:cancelled)}),
      fixed_map(%{operation_id: integer(0..9), status: constant(:error), reason: any_string()}),
      gen all id <- integer(0..9), name <- any_string(), data <- binary() do
        %{operation_id: id, status: :selected, name: name, data: data, size: byte_size(data)}
      end
    ])
  end

  defp valid_value(:click) do
    one_of([
      constant(:none),
      fixed_map(%{modifiers: list_of(member_of([:primary, :ctrl, :alt, :shift]), max_length: 3)})
    ])
  end

  defp valid_value(:command), do: member_of([:none, %{repeat: true}])

  defp valid_value(:change) do
    one_of([
      any_string(),
      boolean(),
      float(),
      list_of(any_string(), max_length: 3),
      list_of(float(), max_length: 3)
    ])
  end

  defp valid_value(:release), do: float()
  defp valid_value(:select), do: one_of([constant(nil), any_string()])

  defp valid_value(type) when type in [:search, :submit, :link, :keydown, :keyup],
    do: any_string()

  defp valid_value(:range), do: fixed_map(%{first: integer(0..9), last: integer(0..9)})
  defp valid_value(type) when type in [:focus, :blur], do: fixed_map(%{id: any_string()})

  defp valid_value(:pointer) do
    one_of([
      fixed_list([member_of([0, 1, 2.0]), float(), float(), float(), float()]),
      fixed_map(%{
        phase: member_of([:down, :move, :up]),
        x: float(),
        y: float(),
        width: float(),
        height: float()
      })
    ])
  end

  defp valid_value(:scroll) do
    number = float(min: 0.0)

    fixed_map(%{
      offset_y: number,
      max_offset_y: number,
      viewport_height: number,
      content_height: number
    })
  end

  defp valid_value(type) when type in [:item_drag_start, :item_drag_end],
    do: fixed_list([any_string()])

  defp valid_value(type) when type in [:item_drag_over, :item_drop],
    do: fixed_list([any_string(), any_string(), member_of(["before", "after"])])

  defp valid_value(:window_appearance), do: member_of([:light, :dark])
  defp valid_value(:ui_scale), do: float(min: 0.5, max: 4.0)

  defp valid_value(:window_state) do
    fixed_map(%{
      minimized: member_of([true, false, nil]),
      maximized: boolean(),
      fullscreen: boolean(),
      scale: float(min: 1.0, max: 3.0)
    })
  end

  defp valid_value(type)
       when type in [:clipboard_write, :copy, :window_close_request] or
              type in [:window_focus, :window_blur, :window_closed],
       do: constant(:none)

  defp valid_value(type) when type in [:selection, :range_geometry],
    do: list_of(wire_term(), max_length: 2)

  # Editing and geometry facts: any map.
  defp valid_value(_type), do: map_of(member_of([:id, :line, :x]), wire_term(), max_length: 2)

  defp transfer(payload) do
    fixed_map(%{
      session_id: integer(1..9),
      target_id: string(:alphanumeric, min_length: 1, max_length: 12),
      x: float(),
      y: float(),
      coordinate_space: constant("template_points"),
      payload: payload
    })
  end

  defp payload do
    gen all payload <-
              optional_map(%{
                text: one_of([constant(nil), text()]),
                external_paths:
                  list_of(string(:printable, min_length: 1, max_length: 12), max_length: 3)
              }),
            payload <- maybe_damaged(payload) do
      payload
    end
  end
end
