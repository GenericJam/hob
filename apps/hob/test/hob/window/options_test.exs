defmodule Hob.Window.OptionsTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Hob.Window.Options

  @defaults %{
    title: "",
    size: nil,
    min_size: nil,
    resizable: true,
    chrome: :system,
    place: nil,
    remember: nil
  }

  property "valid options are kept, and the others get their defaults" do
    size = tuple({positive_integer(), positive_integer()})

    valid =
      fixed_map(%{
        title: string(:printable, max_length: 100),
        size: one_of([constant(nil), size]),
        min_size: one_of([constant(nil), size]),
        resizable: boolean(),
        chrome: member_of([:system, :content]),
        place: constant(%Hob.WindowPlacement{x: -5, y: 0.5, width: 10, height: 10}),
        remember: member_of([nil, :main, "main window", {:note, 7}])
      })

    check all(options <- valid, names <- list_of(member_of(Map.keys(@defaults)))) do
      given = Map.take(options, names)
      assert Options.new!(Map.to_list(given)) == Map.merge(@defaults, given)
    end
  end

  test "a title may have a file's name in it, whatever bytes that has" do
    assert Options.new!(title: <<"caf", 233, ".jpg">>).title == "caf\uFFFD.jpg"
    assert Options.new!(title: <<"a", 0, "b">>).title == "a\uFFFDb"
  end

  defmodule Odd do
    def __hob_window_options__, do: :persistent_term.get(__MODULE__)
  end

  test "a module's own options are checked too" do
    on_exit(fn -> :persistent_term.erase(Odd) end)

    for options <- [:no_list, [:title], [width: 480], [size: 480]] do
      :persistent_term.put(Odd, options)
      assert_raise ArgumentError, fn -> Options.new!(Odd, title: "A") end
    end
  end

  test "a wrong value or name raises, and the value is not quoted" do
    wrong = [
      title: nil,
      title: :secret,
      title: String.duplicate("a", 513),
      size: {0, 10},
      size: {10.5, 10},
      size: {10, 10, 10},
      size: [10, 10],
      min_size: {10, -1},
      resizable: nil,
      chrome: :none,
      place: %{x: 1, y: 1, width: 1, height: 1},
      place: %Hob.WindowPlacement{x: "1", y: 1, width: 1, height: 1},
      remember: true,
      remember: "",
      remember: 1,
      remember: {:secret, self()}
    ]

    for {name, value} <- wrong do
      error = assert_raise ArgumentError, fn -> Options.new!([{name, value}]) end
      assert error.message =~ "option #{inspect(name)} must be"
      refute error.message =~ "secret"
    end

    # Only the names: the values can come from the assigns.
    for opts <- [[unknown: "secret"], [title: "secret", title: "secret"]] do
      error = assert_raise ArgumentError, fn -> Options.new!(opts) end
      assert error.message =~ inspect(elem(hd(opts), 0))
      refute error.message =~ "secret"
    end

    for opts <- [[commands: []], [root: Hob.Window], [:title], %{title: "a"}, nil] do
      assert_raise ArgumentError, fn -> Options.new!(opts) end
    end

    assert Options.new!(title: String.duplicate("a", 512)).title != ""
  end
end
