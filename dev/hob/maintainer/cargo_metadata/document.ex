defmodule Hob.Maintainer.CargoMetadata.Document do
  @moduledoc "Decoded `cargo metadata` document used by maintainer tooling."

  use JSONCodec, strict: true, fast_path: :json

  defstruct packages: [], resolve: nil

  @type t :: %__MODULE__{
          packages: [Hob.Maintainer.CargoMetadata.Package.t()],
          resolve: Hob.Maintainer.CargoMetadata.Resolve.t()
        }
end
