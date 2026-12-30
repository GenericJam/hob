defmodule Hob.Codegen.Native.Vanilla.Definitions do
  @moduledoc "Defines vanilla-host component metadata from neutral declarations."
  use RustQ.Meta
  require Hob.Codegen.Native.Component.Macros
  Hob.Codegen.Native.Component.Macros.define_components(:vanilla)
end
