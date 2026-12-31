defmodule Hob.Native.GPUI.EventsTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  import ExUnit.CaptureLog

  alias Hob.Event.Tag
  alias Hob.Native.GPUI.Events

  @states [:range, :bounds, :scroll]

  test "the pointer's phase is a word" do
    pointer = &native(:pointer, :crop, [&1, 1.5, -2.0, 30.0, 40.0])

    assert [{:pointer, :crop, down}, {:pointer, :crop, move}, {:pointer, :crop, up}] =
             Events.from_native([pointer.(0.0), pointer.(1.0), pointer.(2.0)])

    assert down == %{phase: :down, x: 1.5, y: -2.0, width: 30.0, height: 40.0}
    assert %{phase: :move} = move
    assert %{phase: :up} = up
  end

  test "what was typed into a masked field is marked" do
    typed = native(:change, :secret, "hunter2")

    assert Events.from_native([Map.put(typed, :masked, true), typed]) == [
             {:masked, {:change, :secret, "hunter2"}},
             {:change, :secret, "hunter2"}
           ]
  end

  test "a file that was picked, or wasn't" do
    selected = %{operation_id: 1, status: :selected, name: "a.png", size: 2, data: <<1, 2>>}

    for {native, told} <- [
          {selected, {:ok, %{name: "a.png", data: <<1, 2>>}}},
          {%{operation_id: 1, status: :cancelled}, :cancelled},
          {%{operation_id: 1, status: :error, reason: "too big"}, {:error, "too big"}}
        ],
        do: assert(Events.from_native([native(:file, 7, native)]) == [{:file, 7, told}])
  end

  test "what was pasted, dropped or was too large, which the log says" do
    path = <<"/tmp/caf", 233>>
    given = %{text: nil, external_paths: [path], refused: nil}
    refused = %{text: nil, external_paths: [], refused: :too_large}
    drop = &native(:drop, :add, %{target_id: "zone", x: 1.0, y: 2.0, payload: &1})

    assert Events.from_native([native(:paste, :in, given), drop.(given)]) == [
             {:paste, :in, %{text: nil, paths: [path]}},
             {:drop, :add, %{paths: [path], x: 1.0, y: 2.0}}
           ]

    log =
      capture_log(fn ->
        assert Events.from_native([native(:paste, :in, refused), drop.(refused)]) == [
                 {:paste, :in, %{refused: :too_large}},
                 {:drop, :add, %{refused: :too_large, x: 1.0, y: 2.0}}
               ]
      end)

    assert log =~ "a paste wasn't taken"
    assert log =~ ~s(files dropped on "zone" weren't taken)
  end

  test "of a place only the newest one waiting comes, and never another's" do
    events = [
      native(:range, :a, %{first: 0, last: 9}),
      native(:change, :a, "x"),
      native(:range, :b, %{first: 5, last: 6}),
      native(:range, :a, %{first: 50, last: 59}),
      native(:change, :a, "x")
    ]

    assert Events.from_native(events) == [
             {:change, :a, "x"},
             {:range, :b, %{first: 5, last: 6}},
             {:range, :a, %{first: 50, last: 59}},
             {:change, :a, "x"}
           ]
  end

  property "only an older state with the same tag is left out, and the order stays" do
    check all given <- list_of({member_of([:range, :scroll, :change]), member_of([:a, :b])}) do
      told =
        given
        |> Enum.with_index()
        |> Enum.map(fn {{kind, tag}, at} -> native(kind, tag, at) end)
        |> Events.from_native()

      numbers = Enum.map(told, &elem(&1, 2))
      assert numbers == Enum.sort(numbers)

      for {{kind, tag}, at} <- Enum.with_index(given) do
        newer? = {kind, tag} in Enum.drop(given, at + 1)
        assert {kind, tag, at} in told == (kind not in @states or not newer?)
      end
    end
  end

  defp native(kind, tag, value),
    do: %{type: kind, window_id: 1, event: Tag.encode(kind, tag), value: value}
end
