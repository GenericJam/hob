defmodule Hob.Codegen.Native.Schema do
  @moduledoc "Composes generated native schema, decoder, dispatch, renderer, and registry items."

  alias Hob.Codegen.Native.Accessibility
  alias Hob.Codegen.Native.Component.Definitions
  alias Hob.Codegen.Native.ComponentContracts
  alias Hob.Codegen.Native.Decoder
  alias Hob.Codegen.Native.Dispatch
  alias Hob.Codegen.Native.Elements
  alias Hob.Codegen.Native.Registry
  alias Hob.Codegen.Native.RendererDispatch
  alias Hob.Codegen.Native.SchemaTypes
  alias Hob.Codegen.Native.Style
  alias RustQ.Rust.AST

  @spec items() :: [AST.item()]
  def items, do: selected_items()

  defp selected_items do
    component_items =
      [
        ComponentContracts.items(),
        Definitions.items()
      ]

    [
      SchemaTypes.component_kind_item(),
      Decoder.asts(),
      Elements.items(),
      Style.items(Hob.Schema.style_specs()),
      Accessibility.items(),
      component_items,
      SchemaTypes.element_node_item(),
      SchemaTypes.element_tag_item(),
      Dispatch.items(),
      RendererDispatch.item()
    ]
    |> List.flatten()
  end

  @spec registry_items() :: [AST.item()]
  def registry_items, do: Registry.items()
end
