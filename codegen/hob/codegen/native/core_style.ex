defmodule Hob.Codegen.Native.CoreStyle do
  @moduledoc "Generates the renderer-independent style model owned by hob_core."

  alias RustQ.Rust.AST, as: AST
  alias RustQ.Rust.AST.Builder, as: A

  @spec items() :: [AST.item()]
  def items do
    # State styles are interactivity the native containers apply; the core model has none.
    fields = for spec <- Hob.Schema.style_specs(), spec.type != :states, do: field(spec)

    [
      %AST.Enum{
        name: :Length,
        variants: [
          %AST.EnumVariant{name: :Auto, tuple: []},
          %AST.EnumVariant{name: :Pixels, tuple: [A.type_path(:f32)]},
          %AST.EnumVariant{name: :Rems, tuple: [A.type_path(:f32)]},
          %AST.EnumVariant{name: :Fraction, tuple: [A.type_path(:f32)]}
        ],
        derive: [:Clone, :Copy, :Debug, :PartialEq],
        attrs: [],
        vis: :pub
      },
      %AST.Struct{
        name: :Style,
        fields: fields,
        derive: [:Clone, :Debug, :Default, :PartialEq],
        attrs: [],
        vis: :pub
      },
      A.const(:STYLE_WORDS, {:ref, {:slice, {:ref, :str}}}, A.slice(words()), vis: :pub)
    ]
  end

  # Every word a style can have, in the order Rust searches them: those the renderer knows, and those of
  # the classes, some of which the containers read themselves (`overflow: scroll`).
  defp words do
    specs = for %{type: :atom_string} = spec <- Hob.Schema.style_specs(), do: spec
    names = MapSet.new(specs, & &1.name)
    rendered = for spec <- specs, word <- rendered_words(spec.render), do: word

    written =
      for class <- Hob.Tailwind.fixed(),
          {name, word} <- Hob.Tailwind.normalize(class).style,
          name in names,
          do: to_string(word)

    (rendered ++ written) |> Enum.uniq() |> Enum.sort()
  end

  defp rendered_words({:enum_methods, words}), do: Enum.map(words, &elem(&1, 0))
  defp rendered_words({:enum_values, _method, words}), do: Enum.map(words, &elem(&1, 0))
  defp rendered_words(_render), do: []

  defp field(spec) do
    %AST.StructField{name: spec.field, type: field_type(spec.type), vis: :pub}
  end

  defp field_type({:atom_eq, _expected}), do: A.type_path(:bool)
  defp field_type(:atom_string), do: option(A.type_path(:Word))
  defp field_type(:group), do: option(A.type_path(:String))
  defp field_type(:color), do: option(A.type_path(:StyleColor))

  defp field_type(type) when type in [:number, :px, :text_size, :radius],
    do: option(A.type_path(:f32))

  defp field_type(:count), do: option(A.type_path(:u16))

  defp field_type(type) when type in [:length, :position_length, :flex_basis],
    do: option(A.type_path(:Length))

  defp option(type), do: A.type_path(:Option, generics: [type])
end
