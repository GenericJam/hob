defmodule Hob.Inspector.FlowSecretsTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Hob.Inspector.Flow

  # Nothing in a secret below is part of `«`, `»`, `…` or the digits of their bytes.
  defp secret do
    pieces = ["h", "u", "2", "\"", "\\", "\n", "\r", "#\{", "é", "日", <<0>>, <<0xFF>>, <<0xE6>>]
    pieces |> member_of() |> list_of(min_length: 1, max_length: 12) |> map(&Enum.join/1)
  end

  # What is left of a scrubbed text. The marks of a quotation go with a secret that has such marks
  # itself, so they don't count.
  defp left(text, secret) do
    scrubbed = scrub(text, secret)
    assert scrubbed =~ "[masked]"
    String.replace(scrubbed, ["[masked]", "\"", "\\", "\uFFFD"], "")
  end

  defp scrub(text, secret), do: Flow.scrub_values(text, [secret])

  test "a secret is masked as inspect and JSON quote it" do
    secret = ~S(hunter2"x\y) <> "\n#\{z}"

    for text <- ["got #{secret}", inspect(got: secret), JSON.encode!(%{got: secret})] do
      masked = scrub(text, secret)
      assert masked =~ "[masked]"
      refute masked =~ "hunter2"
      refute masked =~ "z}"
    end

    # The log says how a process ended: the reason quotes a message that quotes the secret.
    text = inspect({%RuntimeError{message: "no user #{inspect(secret)}"}, []})
    assert scrub(text, secret) == ~S({%RuntimeError{message: "no user \"[masked]\""}, []})
  end

  test "a secret is masked where a long message is cut" do
    assert scrub("a long message hunt…", "hunter2") == "a long message [masked]…"
    assert scrub(~s([error: "hunt…"]), "hunter2") == ~s([error: "[masked]…"])
    assert scrub("a long message hunt...", "hunter2") == "a long message [masked]..."
    assert scrub("wait…", "hunter2") == "wait…"

    # As `Hob.Runtime` logs what a callback returned.
    text = inspect({:ok, %{password: "hunter2"}}, printable_limit: 4)
    assert scrub(text, "hunter2") == ~s({:ok, %{password: "[masked]" <> ...}})
  end

  test "a secret is masked as a key of a map, but not in the name of an argument" do
    term = %{"text" => %{"my text" => "text"}, text: 1}
    assert scrub(term, "text") == %{"[masked]" => %{"my [masked]" => "[masked]"}, text: 1}
    assert Flow.scrub_args(%{"text" => "my text"}, ["text", ""]) == %{"text" => "my [masked]"}
  end

  test "secrets that overlap leave nothing of each other" do
    assert Flow.scrub_values("abcd, hunter…", ["abc", "bcd", "ter", "hunter2"]) ==
             "[masked], [masked]…"
  end

  test "everything in a report is scrubbed, and what isn't text stays" do
    report = %{index: 3, error: "hunter2", logs: [%{message: "got hunter2"}, nil]}

    assert Flow.scrub_values(report, ["hunter2"]) ==
             %{index: 3, error: "[masked]", logs: [%{message: "got [masked]"}, nil]}

    assert Flow.scrub_values(report, []) == report
  end

  property "nothing of a secret is left, however it is written" do
    check all(secret <- secret()) do
      text = "«#{secret}»"
      quoted = inspect(text, binaries: :as_strings)

      assert scrub(text, secret) == "«[masked]»"
      assert scrub(String.replace_invalid(text), secret) == "«[masked]»"
      assert left(quoted, secret) == "«»"
      assert left(inspect(quoted), secret) == "«»"
      assert left(inspect(text, limit: :infinity), secret) in ["«»", "<<194, 171, , 194, 187>>"]

      if String.valid?(secret) do
        assert left(JSON.encode!(text), secret) == "«»"
        assert left(JSON.encode!(quoted), secret) == "«»"
      end
    end
  end

  property "nothing of a secret is left, wherever it is cut" do
    check all(secret <- secret()) do
      quoted = inspect(secret, binaries: :as_strings)

      for written <- [secret, binary_part(quoted, 1, byte_size(quoted) - 2)],
          size <- 1..byte_size(written) do
        cut = "«" <> binary_part(written, 0, size) <> "…"
        assert scrub(cut, secret) == "«[masked]…"

        # Half a character becomes a replacement character, which says nothing.
        replaced = cut |> String.replace_invalid() |> scrub(secret)
        assert String.replace(replaced, ["[masked]", "\uFFFD"], "") == "«…"
      end

      # `«` is one character, and two bytes.
      for limit <- 2..(byte_size(secret) + 1) do
        text = inspect("«" <> secret, printable_limit: limit, limit: limit + 1)

        assert left(text, secret) in ["«", "« <> ...", "<<194, 171, ...>>", "<<194, 171, >>"]
      end
    end
  end

  property "a text without the secret stays as it is" do
    check all(secret <- secret(), text <- string([?A..?F, ?…, ?., ?\s, ?Z])) do
      assert scrub(text, secret) == text
    end
  end
end
