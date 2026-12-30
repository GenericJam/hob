defmodule Hob.Maintainer.CargoMetadata.Package do
  @moduledoc "Decoded Cargo package metadata used by repository validation."

  use JSONCodec, strict: true, fast_path: :json

  defstruct [:id, :name, :version, :license, :source, :manifest_path, targets: []]

  @type t :: %__MODULE__{
          id: String.t(),
          name: String.t(),
          version: String.t(),
          license: String.t() | nil,
          source: String.t() | nil,
          manifest_path: String.t() | nil,
          targets: [Hob.Maintainer.CargoMetadata.Target.t()]
        }
end
