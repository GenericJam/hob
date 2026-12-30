defmodule Hob.Codegen.Native.StyleAdapterTest do
  use ExUnit.Case, async: true

  alias RustQ.Rust

  test "converts every schema-owned style field exactly once" do
    source = Hob.Codegen.Native.StyleAdapter.items() |> Rust.render_all()

    for spec <- Hob.Schema.style_specs(), spec.type != :states do
      assert [_assignment] = Regex.scan(~r/style\.#{spec.field} = wire\.#{spec.field}/, source)
    end

    # State styles are interactivity the native containers apply: no core field.
    refute source =~ "style.states"

    assert source =~ "hob_core::style_wire::length"
    assert source =~ "hob_core::style_wire::definite_length"
    assert RustQ.valid?(source, "generated_style_adapter.rs")
  end
end
