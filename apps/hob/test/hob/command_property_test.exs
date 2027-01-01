defmodule Hob.CommandPropertyTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Hob.{Command, Event, ShownText, WindowSpec}
  alias Hob.TestSupport.Generators

  @modifiers ~w(primary ctrl alt shift)
  @keys Enum.map(Enum.concat(?a..?z, ?0..?9), &<<&1>>) ++
          ~w(up down left right home end pageup pagedown delete backspace space enter escape
             f1 f2 f3 f4 f5 f6 f7 f8 f9 f10 f11 f12)

  # Every shortcut the module documents: the modifiers in order, each once or not at all,
  # then a key.
  @shortcuts for primary <- ["", "primary-"],
                 ctrl <- ["", "ctrl-"],
                 alt <- ["", "alt-"],
                 shift <- ["", "shift-"],
                 key <- @keys,
                 into: MapSet.new(),
                 do: primary <> ctrl <> alt <> shift <> key

  property "a shortcut is accepted unchanged if it is a documented one, else refused" do
    check all shortcut <- shortcut() do
      case refusable(fn -> Command.new("save", shortcut) end) do
        {:ok, command} ->
          assert shortcut in @shortcuts
          assert {"save", ^shortcut, false, _repeat} = Command.to_payload(command)

        :refused ->
          refute shortcut in @shortcuts
      end
    end
  end

  # The native code raises on text that isn't UTF-8, and `Hob.Event` refuses such names.
  property "any window is refused, or has a title the display can show and a command that arrives" do
    check all title <- Generators.any_string(),
              key <- one_of([constant(nil), Generators.any_string()]),
              size <- one_of([tuple({integer(), integer()}), Generators.wire_term()]),
              id <- Generators.any_string() do
      window = fn ->
        WindowSpec.new(title, key: key, size: size, commands: [Command.new(id, "primary-s")])
      end

      with {:ok, window} <- refusable(window) do
        assert ShownText.plain?(window.title)
        assert window.title == title or not ShownText.plain?(title)
        assert {:ok, _event} = Event.normalize(%{type: :command, window_id: 1, event: id})
      end
    end
  end

  test "a shortcut ending in a line break is refused" do
    assert_raise ArgumentError, ~r/one lowercase key/, fn -> Command.new("save", "s\n") end
  end

  test "a command's ID must be UTF-8, and a title is shown as well as it can be" do
    for id <- [<<255>>, <<0>>] do
      assert_raise ArgumentError, ~r/command id/, fn -> Command.new(id, "s") end
    end

    assert WindowSpec.new(<<"a", 0, "b">>).title == "a\uFFFDb"
    assert WindowSpec.new(<<"caf", 233, ".jpg">>).title == "caf\uFFFD.jpg"
  end

  # Refusing is raising `ArgumentError`; anything else raised fails the test.
  defp refusable(build) do
    {:ok, build.()}
  rescue
    ArgumentError -> :refused
  end

  # Modifiers in any order and number with a key, sometimes with something after it.
  defp shortcut do
    near =
      gen all modifiers <- list_of(member_of(@modifiers), max_length: 3),
              modifiers <- member_of([modifiers, Enum.filter(@modifiers, &(&1 in modifiers))]),
              key <- member_of(["", "A", "ä", "f13" | @keys]),
              rest <- frequency([{4, constant("")}, {1, member_of(["\n", " ", "-", "\0"])}]) do
        Enum.join(modifiers ++ [key], "-") <> rest
      end

    frequency([{5, near}, {1, Generators.any_string()}])
  end
end
