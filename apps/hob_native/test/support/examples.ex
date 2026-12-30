defmodule Hob.TestSupport.Examples do
  @moduledoc false

  defdelegate load!(name), to: Hob.Maintainer.ExampleLoader
end
