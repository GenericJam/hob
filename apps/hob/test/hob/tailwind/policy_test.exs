defmodule Hob.Tailwind.PolicyTest do
  use ExUnit.Case, async: false

  test "strict policy rejects unsupported classes during serialization" do
    previous = Application.get_env(:hob, :unknown_classes)
    Application.put_env(:hob, :unknown_classes, :error)

    on_exit(fn ->
      if previous,
        do: Application.put_env(:hob, :unknown_classes, previous),
        else: Application.delete_env(:hob, :unknown_classes)
    end)

    assert_raise ArgumentError, ~r/unsupported Hob classes: misspelled-class/, fn ->
      Hob.Element.to_payload(%Hob.Element{type: :div, attrs: [class: "misspelled-class"]})
    end
  end
end
