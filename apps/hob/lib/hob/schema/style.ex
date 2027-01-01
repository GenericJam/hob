defmodule Hob.Schema.Style do
  @moduledoc "Declarative schema for one renderer-independent style property."

  @enforce_keys [:name, :field, :type]
  defstruct [:name, :field, :type, :render]

  @type value_type ::
          :atom_string
          | :color
          | :number
          | :px
          | :text_size
          | :count
          | :length
          | :position_length
          | :flex_basis
          | :radius
          | :group
          | :states
          | {:atom_eq, atom()}

  @type render ::
          :flex_if_true
          | {:if_true, atom()}
          | {:enum_methods, [{String.t(), atom()}]}
          | {:enum_values, atom(), [{String.t(), [atom()]}]}
          | {:option_method, atom(),
             :color | :px | :length | :position_length | :flex_basis | :f32 | :count}
          | {:option_methods, [atom()], :position_length}

  @type t :: %__MODULE__{
          name: atom(),
          field: atom(),
          type: value_type(),
          render: render() | nil
        }
end
