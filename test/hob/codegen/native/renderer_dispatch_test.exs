defmodule Hob.Codegen.Native.RendererDispatchTest do
  use ExUnit.Case, async: true

  alias Hob.Codegen.Native.RendererDispatch
  alias Hob.Codegen.Native.Renderers
  alias RustQ.Rust
  alias RustQ.Syn

  test "derives one renderer arm for every component contract" do
    source = RendererDispatch.item() |> Rust.render()

    components = component_contracts()
    nodes = Enum.map(components, &node_name/1)
    renderers = Renderers.for_nodes!(nodes)

    for component <- components do
      renderer = Map.fetch!(renderers, node_name(component))
      assert source =~ "ElementNode::#{variant(component.kind)}(node)"
      assert source =~ Enum.map_join(renderer.path, "::", &to_string/1)
    end

    assert source =~ "_ => unreachable!()"
  end

  test "preserves renderer argument contracts discovered from Rust source" do
    source = RendererDispatch.item() |> Rust.render()

    assert source =~ ~r/render_input_component\(\s*element_id,\s*node,\s*context,?\s*\)/
    assert source =~ ~r/render_button_component\(\s*node,\s*context,?\s*\)/
    assert source =~ "context: &mut element::ElementRenderContext<'_, '_>"
  end

  test "each component is rendered in a stack frame of its own" do
    source = RendererDispatch.item() |> Rust.render()
    arms = source |> String.split("ElementNode::") |> Enum.count(&(&1 =~ "(node) =>"))
    assert arms > 10
    assert length(String.split(source, "element::apart(|| ")) - 1 == arms
  end

  test "generated renderer dispatch Rust is structurally valid" do
    source = RendererDispatch.item() |> Rust.render()
    assert [%{name: "render_generated_component_node"}] = Syn.functions(Syn.parse!(source))
    assert RustQ.valid?(source, "generated_renderer_dispatch.rs")
  end

  defp component_contracts do
    Hob.Codegen.Native.Host.components()
    |> Enum.filter(&String.ends_with?(Atom.to_string(&1.kind), "_component"))
  end

  defp node_name(component),
    do:
      component.kind
      |> Atom.to_string()
      |> Macro.camelize()
      |> Kernel.<>("Node")
      |> String.to_atom()

  defp variant(value), do: value |> Atom.to_string() |> Macro.camelize()
end
