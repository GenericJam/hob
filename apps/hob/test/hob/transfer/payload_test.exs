defmodule Hob.Transfer.PayloadTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Hob.Transfer.Payload

  test "normalizes clipboard values into the public payload type" do
    assert {:ok, %{value: %Payload{text: "paste", external_paths: []}}} =
             Hob.Event.normalize(%{
               type: :clipboard,
               window_id: 1,
               event: "clipboard-read",
               value: %{text: "paste", external_paths: []}
             })
  end

  test "normalizes transfer event payloads into the public value type" do
    {:ok, event} =
      Hob.Event.normalize(%{
        type: :drop,
        window_id: 1,
        event: "files-dropped",
        value: %{
          session_id: 17,
          target_id: "drop-zone",
          x: 10.0,
          y: 20.0,
          coordinate_space: "template_points",
          payload: %{text: nil, external_paths: ["/display/tmp/a"]}
        }
      })

    assert %Hob.Transfer.Event{
             session_id: 17,
             target_id: "drop-zone",
             position: {10.0, 20.0},
             coordinate_space: :template_points,
             payload: %Payload{external_paths: ["/display/tmp/a"]}
           } = event.value
  end

  test "builds text and path facts, each path once" do
    payload = Payload.new(text: "hello", external_paths: ["/tmp/a", "/tmp/a", "/tmp/b"])

    assert Payload.to_payload(payload) == %{
             text: "hello",
             external_paths: ["/tmp/a", "/tmp/b"],
             refused: nil
           }
  end

  test "a path is what the system has: any bytes, any length, any number of them" do
    paths =
      [<<"/tmp/caf", 233>>, "/" <> :binary.copy("x", 5_000)] ++ for(n <- 1..5_000, do: "/#{n}")

    assert %Payload{external_paths: ^paths} = Payload.new(external_paths: paths)
  end

  property "paths come back as they were, whatever bytes they are" do
    check all paths <- uniq_list_of(binary(min_length: 1)) do
      payload = Payload.new(external_paths: paths)
      assert payload.external_paths == paths
      assert payload |> Payload.to_payload() |> Payload.new() == payload
    end
  end

  test "the size of all together is limited, and the number of paths" do
    most = :binary.copy("x", 16 * 1_024 * 1_024)
    assert %Payload{} = Payload.new(text: most)
    assert %Payload{} = Payload.new(external_paths: [most, most])

    assert_raise ArgumentError, ~r/no larger than 16 MiB/, fn ->
      Payload.new(text: most <> "x")
    end

    assert_raise ArgumentError, ~r/no more than 16 MiB/, fn ->
      Payload.new(external_paths: [most, "x"])
    end

    many = for n <- 1..100_000, do: "/#{n}"
    assert %Payload{external_paths: ^many} = Payload.new(external_paths: many)

    assert_raise ArgumentError, ~r/no more than 100,000/, fn ->
      Payload.new(external_paths: ["/0" | many])
    end
  end

  test "a refused one brings nothing" do
    assert %Payload{text: nil, external_paths: []} = Payload.new(refused: :too_large)

    for odd <- [%{refused: :too_large, text: "a"}, %{refused: "secret"}],
        do: assert_raise(ArgumentError, ~r/brings nothing/, fn -> Payload.new(odd) end)
  end

  test "rejects malformed text and paths" do
    assert_raise ArgumentError, ~r/valid UTF-8/, fn -> Payload.new(text: <<255>>) end

    for paths <- [[""], [:a]] do
      assert_raise ArgumentError, ~r/non-empty binaries/, fn ->
        Payload.new(external_paths: paths)
      end
    end

    assert_raise ArgumentError, ~r/must be a list/, fn ->
      Payload.new(external_paths: "/tmp/a")
    end
  end
end
