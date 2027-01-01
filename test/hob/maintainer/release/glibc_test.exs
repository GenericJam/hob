defmodule Hob.Maintainer.Release.GlibcTest do
  use ExUnit.Case, async: true

  alias Hob.TestSupport.FakeTool

  test "parses and compares multi-digit GLIBC versions as integer tuples" do
    output = "GLIBC_2.9 GLIBC_2.35 GLIBC_2.36 GLIBC_3.0 GLIBC_2.9"

    assert Hob.Maintainer.Release.Glibc.required_versions(output) == [
             {2, 9},
             {2, 35},
             {2, 36},
             {3, 0}
           ]

    assert Hob.Maintainer.Release.Glibc.parse_version!("2.35") == {2, 35}
    assert_raise ArgumentError, fn -> Hob.Maintainer.Release.Glibc.parse_version!("2") end
  end

  @tag :tmp_dir
  test "accepts an archive at the ceiling and rejects a newer requirement", %{tmp_dir: tmp} do
    archive = archive!(tmp, "libdemo.so")

    supported = FakeTool.create!(tmp, "objdump", "000 GLIBC_2.9\n000 GLIBC_2.35\n")

    assert :ok =
             Hob.Maintainer.Release.Glibc.check_archive!(archive,
               max: {2, 35},
               objdump: supported
             )

    newer = FakeTool.create!(tmp, "objdump", "000 GLIBC_2.36\n")

    assert_raise Mix.Error, ~r/requires GLIBC_2.36, exceeding supported GLIBC_2.35/, fn ->
      Hob.Maintainer.Release.Glibc.check_archive!(archive, max: "2.35", objdump: newer)
    end
  end

  @tag :tmp_dir
  test "rejects malformed native archive inventories", %{tmp_dir: tmp} do
    archive = archive!(tmp, "README.txt")

    assert_raise Mix.Error, ~r/contains no dynamic library/, fn ->
      Hob.Maintainer.Release.Glibc.check_archive!(archive, max: "2.35", objdump: "/usr/bin/true")
    end
  end

  defp archive!(directory, name) do
    input = Path.join(directory, name)
    File.write!(input, "native")
    archive = Path.join(directory, "native.tar.gz")

    :ok =
      :erl_tar.create(
        String.to_charlist(archive),
        [{String.to_charlist(name), String.to_charlist(input)}],
        [:compressed]
      )

    archive
  end
end
