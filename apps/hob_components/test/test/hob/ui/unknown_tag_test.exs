defmodule Hob.UI.UnknownTagTest do
  use ExUnit.Case, async: true

  @html ~w(
    a article aside b br canvas code details dialog em fieldset figure footer form h1 h2 h3 h4 h5 h6 header hr i
    input label li main nav ol option p pre progress section select small strong svg table tbody td textarea th
    thead tr u ul
  )

  test "a tag of HTML is refused with what to write, and that is there" do
    for name <- @html do
      message = message(name)
      assert message =~ ~r/hob has no <#{name}>: .*Its tags are <button>, <div>, /
      [_all, instead] = Regex.run(~r/: (.*) Its tags are/, message)

      for [_all, control] <- Regex.scan(~r/<\.(\w+)/, instead) do
        module = if instead =~ "Hob.UI.Overlay", do: Hob.UI.Overlay, else: Hob.UI
        assert is_map_key(module.__controls__(), String.to_existing_atom(control)), instead
      end

      for [_all, tag] <- Regex.scan(~r/<([a-z]+)/, instead),
          do: assert(String.to_existing_atom(tag) in Hob.Schema.tags(), instead)

      for [_all, classes] <- Regex.scan(~r/class="([^"]*)"/, instead),
          do: assert(Hob.Tailwind.normalize(classes).unknown == [])
    end
  end

  test "a mistyped tag is refused with the nearest" do
    assert message("buton") =~ "hob has no <buton>; did you mean <button>? Its tags are"
    assert message("bogus") =~ "hob has no <bogus>. Its tags are"
  end

  defp message(name) do
    assert_raise(CompileError, fn -> Hob.Template.compile("<#{name} />", __ENV__) end).description
  end
end
