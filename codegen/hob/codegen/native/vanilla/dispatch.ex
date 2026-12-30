defmodule Hob.Codegen.Native.Vanilla.Dispatch do
  @moduledoc "Defines vanilla-host element and component decoder dispatch."
  use RustQ.Meta, callable_modules: [Hob.Codegen.Native.Vanilla.Definitions]
  require Hob.Codegen.Native.Dispatch.Definitions
  Hob.Codegen.Native.Dispatch.Definitions.define_dispatch(:vanilla)
end
