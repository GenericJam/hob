defmodule Hob.Maintainer.Release.ArchiveTest do
  use ExUnit.Case, async: true

  alias Hob.Maintainer.Notices
  alias Hob.Maintainer.Release.Archive
  alias Hob.TestSupport.FakeTool

  test "derives exact RustlerPrecompiled names for each platform" do
    assert Archive.archive_name("0.2.0-rc.2", "x86_64-unknown-linux-gnu", "vanilla") ==
             "libhob_nif-v0.2.0-rc.2-nif-2.15-x86_64-unknown-linux-gnu--vanilla.so.tar.gz"

    assert Archive.archive_name("0.2.0-rc.2", "aarch64-apple-darwin", "gpui-component") ==
             "libhob_nif-v0.2.0-rc.2-nif-2.15-aarch64-apple-darwin--gpui-component.so.tar.gz"

    assert Archive.archive_name("0.2.0-rc.2", "x86_64-pc-windows-msvc", "vanilla-inspect") ==
             "hob_nif-v0.2.0-rc.2-nif-2.15-x86_64-pc-windows-msvc--vanilla-inspect.dll.tar.gz"
  end

  test "validates Linux archive architecture and GLIBC ceiling" do
    archive = archive!("0.2.0-rc.2", "x86_64-unknown-linux-gnu", "vanilla", "native")
    on_exit(fn -> File.rm_rf!(Path.dirname(archive)) end)

    objdump = FakeTool.create!("objdump", "000 GLIBC_2.35\n")
    file = FakeTool.create!("file", "ELF 64-bit LSB shared object, x86-64\n")

    assert :ok =
             Archive.check!(archive,
               version: "0.2.0-rc.2",
               target: "x86_64-unknown-linux-gnu",
               variant: "vanilla",
               tools: %{objdump: objdump, file: file}
             )
  end

  test "validates macOS system linkage" do
    archive = archive!("0.2.0-rc.2", "aarch64-apple-darwin", "gpui-component", "native")
    on_exit(fn -> File.rm_rf!(Path.dirname(archive)) end)

    file = FakeTool.create!("file", "Mach-O 64-bit dynamically linked shared library arm64\n")

    otool =
      FakeTool.create!("otool", """
      libhob_nif.so:
        /System/Library/Frameworks/AppKit.framework/Versions/C/AppKit (compatibility version 45.0.0)
        /usr/lib/libSystem.B.dylib (compatibility version 1.0.0)
      """)

    assert :ok =
             Archive.check!(archive,
               version: "0.2.0-rc.2",
               target: "aarch64-apple-darwin",
               variant: "gpui-component",
               tools: %{file: file, otool: otool}
             )
  end

  test "validates Windows PE architecture and system dependencies" do
    archive = archive!("0.2.0-rc.2", "x86_64-pc-windows-msvc", "vanilla", "native")
    on_exit(fn -> File.rm_rf!(Path.dirname(archive)) end)

    dumpbin =
      FakeTool.create!("dumpbin", %{
        "/headers" => "8664 machine (x64)\n",
        "/dependents" =>
          "kernel32.dll\nVCRUNTIME140.dll\nPSAPI.DLL\napi-ms-win-crt-runtime-l1-1-0.dll\n"
      })

    assert :ok =
             Archive.check!(archive,
               version: "0.2.0-rc.2",
               target: "x86_64-pc-windows-msvc",
               variant: "vanilla",
               tools: %{dumpbin: dumpbin}
             )
  end

  test "refuses an archive without the third-party notices, or with others" do
    for notices <- [nil, "others"] do
      archive = archive!("0.2.0", "x86_64-unknown-linux-gnu", "vanilla", "native", notices)
      on_exit(fn -> File.rm_rf!(Path.dirname(archive)) end)

      assert_raise Mix.Error, ~r/THIRD_PARTY_NOTICES/, fn ->
        Archive.check!(archive,
          version: "0.2.0",
          target: "x86_64-unknown-linux-gnu",
          variant: "vanilla"
        )
      end
    end
  end

  defp archive!(version, target, variant, contents, notices \\ File.read!(Notices.path())) do
    directory = temp_dir!("archive")
    name = Archive.archive_name(version, target, variant)
    extension = name |> String.trim_trailing(".tar.gz") |> Path.extname()
    library = Path.join(directory, "hob_nif#{extension}")
    File.write!(library, contents)
    if notices, do: File.write!(Path.join(directory, "THIRD_PARTY_NOTICES.md"), notices)
    archive = Path.join(directory, name)

    # Not from inside the folder: the working directory is that of all tests, and of what they start.
    files =
      for file <- File.ls!(directory),
          do: {String.to_charlist(file), directory |> Path.join(file) |> String.to_charlist()}

    :ok = :erl_tar.create(String.to_charlist(archive), files, [:compressed])

    archive
  end

  defp temp_dir!(name) do
    path =
      Path.join(
        System.tmp_dir!(),
        "hob-archive-test-#{name}-#{System.unique_integer([:positive])}"
      )

    File.mkdir_p!(path)
    path
  end
end
