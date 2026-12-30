defmodule Hob.Codegen.Native.Vanilla.SchemaTypes do
  @moduledoc "Defines vanilla-host schema types from neutral declarations."
  use RustQ.Meta
  require Hob.Codegen.Native.SchemaType.Macros
  Hob.Codegen.Native.SchemaType.Macros.define_schema_types(:vanilla)
end
