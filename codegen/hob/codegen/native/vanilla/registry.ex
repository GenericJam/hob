defmodule Hob.Codegen.Native.Vanilla.Registry do
  @moduledoc "Defines the vanilla-host component registry implementation."
  use RustQ.Meta,
    rust_sources: ["apps/hob_native/native/src/element/component_registry.rs"]

  require Hob.Codegen.Native.Registry.Definitions
  Hob.Codegen.Native.Registry.Definitions.define_registry(:vanilla)
end
