defmodule Hob.PathsTest do
  # HOB_HOME is the whole VM's.
  use ExUnit.Case, async: false
  use ExUnitProperties

  alias Hob.Paths
  alias Hob.TestSupport.OtherCopy
  alias Hob.TestSupport.StorageGenerators

  @moduletag :tmp_dir

  @folders [&Paths.data/2, &Paths.config/2, &Paths.cache/2, &Paths.log/2]

  setup do
    System.delete_env("HOB_HOME")
    on_exit(fn -> System.delete_env("HOB_HOME") end)
  end

  test "the folders are the system's own in production, also when HOB_HOME is empty" do
    on_exit(fn -> Mix.env(:test) end)
    Mix.env(:prod)

    for set <- [&System.delete_env/1, &System.put_env(&1, "")] do
      set.("HOB_HOME")
      assert Paths.data(:demo, create: false) == "#{:filename.basedir(:user_data, "demo")}"
      assert Paths.config("demo", create: false) == "#{:filename.basedir(:user_config, "demo")}"
      assert Paths.cache(:demo, create: false) == "#{:filename.basedir(:user_cache, "demo")}"
      assert Paths.log("demo", create: false) == "#{:filename.basedir(:user_log, "demo")}"
    end
  end

  @tag :unix
  test "under Mix they are in the project, away from the installed app", %{tmp_dir: tmp_dir} do
    assert Paths.data(:demo, create: false) == Path.expand("tmp/test/demo/data")
    assert Paths.log(:demo, create: false) == Path.expand("tmp/test/demo/log")

    # Without Mix, as when it is installed, they are the system's.
    System.put_env("HOB_HOME", tmp_dir)
    app = OtherCopy.start(:data_folder, [])
    assert OtherCopy.next(app) == "#{:filename.basedir(:user_data, "demo")}"
  end

  test "a folder is made when it is asked for, unless create: false", %{tmp_dir: tmp_dir} do
    System.put_env("HOB_HOME", Path.join(tmp_dir, "home"))

    path = Paths.data(:demo, create: false)
    refute File.exists?(Path.join(tmp_dir, "home"))
    assert Paths.data(:demo) == path
    assert File.dir?(path)
  end

  test "a relative HOB_HOME starts at the current folder" do
    System.put_env("HOB_HOME", "somewhere")
    assert Paths.data(:demo, create: false) == Path.join(File.cwd!(), "somewhere/demo/data")
  end

  test "names that can't be a folder are refused" do
    for app <- ["", ".", "..", "a/b", "a\\b", "a\0b", nil, true, 1] do
      assert_raise ArgumentError, fn -> Paths.data(app, create: false) end
    end
  end

  property "under HOB_HOME no two apps and no two kinds of file share a folder", %{
    tmp_dir: tmp_dir
  } do
    System.put_env("HOB_HOME", tmp_dir)

    check all(apps <- uniq_list_of(StorageGenerators.name(), min_length: 2, max_length: 4)) do
      paths = for app <- apps, folder <- @folders, do: folder.(app, create: false)

      assert Enum.uniq(paths) == paths

      for one <- paths, other <- paths, one != other do
        refute String.starts_with?(one, other <> "/")
      end

      for path <- paths, do: assert(String.starts_with?(path, tmp_dir <> "/"))
    end
  end
end
