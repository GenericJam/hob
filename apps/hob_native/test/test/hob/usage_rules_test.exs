# The code an agent copies from `usage-rules.md`, compiled and run as it stands.
defmodule Hob.UsageRulesTest do
  use Hob.Test, async: true

  alias Hob.Maintainer.Readme

  @hob Path.expand("../../../../hob", __DIR__)
  @page Path.join(@hob, "usage-rules.md")

  # The page's own test becomes one of this suite, as it would in the reader's project.
  [window, windows, menus, test] = @page |> File.read!() |> Readme.elixir_blocks()
  Readme.compile!([window, windows, "defmodule MyApp.Menus do\n#{menus}\nend", test], @page)

  for [name] <-
        Regex.scan(~r/`([a-z-]+\/[a-z-]+\.md)`/, File.read!(@page), capture: :all_but_first),
      not File.regular?(Path.join([@hob, "guides", name])),
      do: raise("#{@page} names a guide that isn't there: #{name}")

  test "its menus and shortcuts are right on every system" do
    menus = Module.concat(["MyApp.Menus"])
    assert Hob.Menu.validate(menus.menus(%{}), app_name: "Notes") == :ok
    assert [{"primary-d", :delete}] = menus.shortcuts(%{})
  end
end
