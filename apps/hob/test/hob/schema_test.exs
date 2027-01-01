defmodule Hob.SchemaTest do
  use ExUnit.Case, async: true

  test "defines the neutral core schema independently" do
    assert Hob.Schema.tags() == [
             :div,
             :button,
             :layer,
             :span,
             :scroll,
             :list,
             :item,
             :text_surface,
             :text_input,
             :img,
             :ui_icon,
             :text,
             :ui_edge_fade,
             :ui_frost,
             :ui_paint
           ]

    assert :text_surface in Hob.Schema.identified_tags()
    assert Hob.Schema.component!(:text_surface).required_events == []
    assert Enum.map(Hob.Schema.stateful_components(), & &1.kind) == [:text_surface]
    assert :raster in Hob.Schema.resources()
    assert :border_radius in Hob.Schema.styles()
    assert :font_weight in Hob.Schema.styles()
  end

  test "retains neutral defaults and validation" do
    assert %{max_lines: 8, min_lines: 1} = Hob.Schema.defaults(:text_surface)

    assert_raise ArgumentError, ~r/unknown Hob component/, fn ->
      Hob.Schema.component!(:unknown)
    end
  end
end
