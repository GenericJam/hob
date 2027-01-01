defmodule Hob.Components.Schema do
  @moduledoc """
  Conventional component declarations owned by the `hob_components` package.

  The current native protocol remains coordinated with `Hob.Schema` while the
  declarations migrate package by package. This module is the stable schema
  owner consumed by component builders and explicit host composition.
  """

  @behaviour Hob.Schema.Provider

  alias Hob.Schema.Component.Docs
  alias Hob.Template.Control

  @components Hob.Components.Schema.Declarations.components()

  @registry Hob.Schema.Registry.from_components(Hob.Schema.Surfaces.components() ++ @components)

  @impl true
  @doc "Returns conventional component declarations in protocol order."
  @spec components() :: [Hob.Schema.Component.t()]
  def components, do: @components

  @doc "Returns one conventional or component-package-authored surface declaration."
  @spec component!(atom()) :: Hob.Schema.Component.t()
  def component!(tag) when is_atom(tag), do: Hob.Schema.Registry.component!(@registry, tag)

  @doc "Returns defaults for one conventional component."
  @spec defaults(atom()) :: map()
  def defaults(tag) do
    tag
    |> component!()
    |> Map.fetch!(:attrs)
    |> Enum.reduce(%{}, fn
      {name, {:default, _type, value}}, defaults -> Map.put(defaults, name, value)
      {name, :boolean}, defaults -> Map.merge(defaults, %{name => false})
      {name, :string_list}, defaults -> Map.put(defaults, name, [])
      {_name, _type}, defaults -> defaults
    end)
  end

  @doc "Applies conventional component defaults to an assigns map."
  @spec apply_defaults(map(), atom()) :: map()
  def apply_defaults(assigns, tag) when is_map(assigns),
    do: defaults(tag) |> Map.merge(Hob.Schema.text_ids(assigns))

  @doc "Validates conventional component assigns through the shared protocol validator."
  @spec validate_component_assigns!(map(), atom(), [atom()]) :: map()
  def validate_component_assigns!(assigns, tag, extra_attrs \\ []) do
    component = component!(tag)
    Hob.Schema.validate_component_assigns!(assigns, component, extra_attrs)
  end

  @doc "Returns generated public option documentation for a component tag."
  @spec component_options_doc(atom()) :: String.t()
  def component_options_doc(tag), do: tag |> component!() |> Docs.options_doc()

  # These show their label, so it may stand between their tags.
  @label_between_tags ~w(ui_button ui_checkbox ui_switch ui_sidebar_item ui_table_column ui_separator)a

  # Drawing them raises if nothing stands between their tags.
  @inside ~w(ui_split ui_pan_zoom ui_data_table)a

  @doc """
  The components of the schema that `module`, which is being compiled, has a function for, as
  `c:Hob.Template.Control.__controls__/0` gives them.
  """
  @spec controls(module()) :: %{atom() => Control.t()}
  def controls(module) do
    components =
      Map.new(Hob.Schema.Surfaces.components() ++ @components, &{to_string(&1.tag), &1})

    for {function, 1} <- Module.definitions_in(module, :def),
        component = components["ui_#{function}"],
        into: %{} do
      slots =
        for {slot, _needed} <- component.public_slots,
            do: {slot, components["#{component.tag}_#{slot}"]}

      {function, Control.from_component(component, slots, known(component.tag))}
    end
  end

  defp known(tag) when tag in @inside, do: [inside: :required]
  defp known(tag), do: [label_between_tags: tag in @label_between_tags]

  @doc "Defines public component option types from conventional declarations."
  defmacro define_component_option_types(definitions) do
    definitions |> Macro.expand(__CALLER__) |> Docs.option_types_ast(&component!/1)
  end
end
