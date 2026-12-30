defmodule Hob.Maintainer.NativeWorkspaceTest do
  use ExUnit.Case, async: false

  alias Hob.Maintainer.NativeWorkspace

  test "loads decoded metadata from the repository workspace" do
    metadata = NativeWorkspace.metadata!(["--no-default-features", "--features", "vanilla-host"])

    assert Enum.any?(metadata.packages, &(&1.name == "hob_nif"))
  end
end
