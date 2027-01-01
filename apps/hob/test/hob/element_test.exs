defmodule Hob.ElementTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Hob.Element
  alias Hob.Element.RefusedError
  alias Hob.ShownText
  alias Hob.Text.BlockProjection
  alias Hob.Text.InlineProjection
  alias Hob.Text.Position

  @cafe <<"caf", 233, ".jpg">>
  @shown "caf\uFFFD.jpg"

  property "a text may be any bytes: what is UTF-8 stays, the rest and a zero byte is shown as U+FFFD" do
    check all bytes <- one_of([binary(), string(:printable), bytes_in_text()]) do
      field = %Element{type: :text_input, attrs: [id: "field", value: bytes, placeholder: bytes]}
      payload = Element.to_payload(%Element{type: :div, children: [bytes, field]})
      assert %{children: [text, %{attrs: %{value: value, placeholder: placeholder}}]} = payload

      assert text == value and text == placeholder
      assert ShownText.plain?(text)
      if ShownText.plain?(bytes), do: assert(text == bytes)
      # A field sends what it shows. Kept by the app and shown again it is the same: no edit.
      assert Element.to_payload(text) == text
    end
  end

  test "names for screen readers, tooltips and choices are texts too" do
    attrs = [
      accessibility_role: "group",
      id: "a",
      title: @cafe,
      accessibility_label: @cafe,
      drag_id: "a",
      drag_label: @cafe
    ]

    payload = Element.to_payload(%Element{type: :div, attrs: attrs})
    assert %{title: @shown, accessibility_label: @shown, drag_label: @shown} = payload.attrs

    options = [%{value: "a", label: @cafe}]
    select = %Element{type: :ui_select, attrs: [id: "a", label: @cafe, options: options]}

    assert %{label: @shown, options: [%{value: "a", label: @shown}]} =
             Element.to_payload(select).attrs

    position = %Position{line: 0, utf16_offset: 0}
    assert InlineProjection.new(position, @cafe).text == @shown
    assert BlockProjection.new(0, @cafe).text == @shown
  end

  test "what comes back in an event is refused by name, and never sent as something else" do
    refused = [
      {:item, [id: @cafe], ~r/^id on a item isn't UTF-8/},
      {:div, [id: "a", drag_id: @cafe], ~r/^drag_id on a div/},
      {:div, ["phx-click": "open:" <> @cafe], ~r/^phx-click on a div/},
      {:ui_tree, [id: "a", expanded: ["b", @cafe]], ~r/^expanded on a ui_tree/},
      {:ui_select, [id: "a", value: @cafe], ~r/^value on a ui_select/},
      {:ui_select, [id: "a", options: [%{value: @cafe, label: "b"}]], ~r/^options on a ui_select/}
    ]

    for {type, attrs, message} <- refused do
      error =
        assert_raise RefusedError, message, fn ->
          Element.to_payload(%Element{type: type, attrs: attrs})
        end

      refute error.message =~ "caf"
    end
  end

  test "a zero byte is shown as U+FFFD, refused in an ID, and left alone in what is copied" do
    zero = <<"a", 0, "b">>
    shown = "a\uFFFDb"
    position = %Position{line: 0, utf16_offset: 0}

    attrs = [id: "a", label: zero, clipboard_text: zero]
    button = Element.to_payload(%Element{type: :ui_button, attrs: attrs, children: [zero]})
    assert %{attrs: %{label: ^shown, clipboard_text: ^zero}, children: [^shown]} = button

    assert InlineProjection.new(position, zero).text == shown
    assert BlockProjection.new(0, zero).text == shown

    for attrs <- [[id: zero], [id: "a", drag_id: zero]] do
      assert_raise RefusedError, ~r/zero byte/, fn ->
        Element.to_payload(%Element{type: :div, attrs: attrs})
      end
    end
  end

  test "a picture's bytes stay as they are" do
    raster = Hob.Raster.new(1, 1, <<255, 0, 233, 255>>)
    image = %Element{type: :img, attrs: [raster: raster]}
    assert Element.to_payload(image).attrs.raster.data == <<255, 0, 233, 255>>
  end

  # Most random bytes are no text at all. These are, with something wrong in between.
  defp bytes_in_text do
    gen(
      all parts <- list_of(one_of([string(:printable), binary(max_length: 3)])),
          do: IO.iodata_to_binary(parts)
    )
  end
end
