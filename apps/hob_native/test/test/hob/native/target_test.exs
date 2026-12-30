defmodule Hob.Native.TargetTest do
  use ExUnit.Case, async: true

  test "maps supported runtime architecture names to the published Rust targets" do
    assert Hob.Native.Target.triple("x86_64-pc-linux-gnu") == "x86_64-unknown-linux-gnu"
    assert Hob.Native.Target.triple("x86_64-unknown-linux-gnu") == "x86_64-unknown-linux-gnu"
    assert Hob.Native.Target.triple("aarch64-apple-darwin") == "aarch64-apple-darwin"
    assert Hob.Native.Target.triple("x86_64-pc-windows") == "x86_64-pc-windows-msvc"
    assert Hob.Native.Target.triple("x86_64-pc-windows-msvc") == "x86_64-pc-windows-msvc"
  end

  test "a source build without Rust or, on Windows, the C++ build tools says what to install" do
    found = fn _name -> "/usr/bin/tool" end
    none = fn _name -> nil end
    no_env = fn _name -> nil end
    missing = &Hob.Native.Target.missing_build_tools/1

    assert missing.(os: {:unix, :linux}, find_executable: none) =~ "Install Rust with rustup"
    assert missing.(os: {:unix, :linux}, find_executable: found) == nil

    windows = [os: {:win32, :nt}, find_executable: found, env: no_env]

    no_tools = missing.([{:vc_tools?, fn -> false end} | windows])
    assert no_tools =~ "Visual Studio 2022 Build Tools"
    assert no_tools =~ ~s("Desktop development with C++" workload)

    assert missing.([{:vc_tools?, fn -> true end} | windows]) == nil

    # A developer prompt has the tools set up, whatever the installer says.
    prompt = Keyword.put(windows, :env, &if(&1 == "VCINSTALLDIR", do: "C:/VS/VC/"))
    assert missing.([{:vc_tools?, fn -> false end} | prompt]) == nil

    assert missing.(os: {:win32, :nt}, find_executable: none) =~ "x86_64-pc-windows-msvc"
  end

  test "rejects architectures without published precompiled hosts" do
    assert Hob.Native.Target.triple("aarch64-unknown-linux-gnu") == nil
    assert Hob.Native.Target.triple("x86_64-unknown-linux-musl") == nil
    assert Hob.Native.Target.triple("x86_64-apple-darwin") == nil
    assert Hob.Native.Target.triple("aarch64-pc-windows") == nil
  end
end
