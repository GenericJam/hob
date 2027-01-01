defmodule Hob.UI.UnknownTagTest do
  # Compiles modules.
  use ExUnit.Case, async: false

  @html ~w(
    a article aside b body br canvas code del details dialog em fieldset figure footer form h1 h2 h3 h4 h5 h6 header
    hr i input label li main nav ol option p pre progress s section select small strong svg table tbody td
    textarea th thead tr u ul
  )

  # From answers of models that had read nothing about hob.
  @invented ~w(
    row hstack column stack vstack box container text_field spacer separator heading scroll_view modal
  )

  # What the message for a tag proposes, filled in with what the compiler then asks for. EVENT is how the
  # message writes an event.
  @filled %{
    "<.button>" => ~S|<.button id="a" label="A" />|,
    "<.input>" => ~S|<.input id="a" label="A" CHANGE />|,
    ~S|<.input multiline submit_policy="newline">| =>
      ~S|<.input multiline submit_policy="newline" id="a" label="A" CHANGE />|,
    "<.checkbox>" => ~S|<.checkbox id="a" label="A" CHANGE />|,
    "<.radio_group>" =>
      ~S|<.radio_group id="a" label="A" value="A" options={[{"a", "A"}]} CHANGE />|,
    "<.slider>" => ~S|<.slider id="a" label="A" CHANGE />|,
    "<.select>" => ~S|<.select id="a" label="A" options={[{"a", "A"}]} CHANGE />|,
    "<.progress>" => ~S|<.progress id="a" label="A" value={1} />|,
    ~S|<.icon file="...">| => ~S|<.icon file="../hob_native/test/support/fixtures/wide.svg" />|,
    "<.separator>" => ~S|<.separator id="a" />|,
    "<.paint>" => ~S|<.paint id="a" commands={[]} />|,
    "<.code_viewer>" =>
      ~S(<.code_viewer id="a" label="A"><.code_line id="b" text="A" /></.code_viewer>),
    "<.accordion>" =>
      ~S|<.accordion id="a" CHANGE><.accordion_item id="b" title="B">b</.accordion_item></.accordion>|,
    "<.data_table>" =>
      ~S|<.data_table id="a" label="A"><.table_column id="b" label="B" /></.data_table>|,
    "<.dialog>" => ~S|<.dialog id="a" title="A" open CHANGE><:content>a</:content></.dialog>|,
    "<img raster={...}>" => ~S|<img label="A" raster={Hob.Raster.new(1, 1, <<0, 0, 0, 0>>)} />|
  }

  for name <- @html ++ @invented, kind <- ["Hob.Window", "Hob.View"] do
    test "<#{name}> in a #{kind}: what the message says to write compiles, and is drawn" do
      {:error, message} = compile(unquote(kind), "<#{unquote(name)} />")
      assert message =~ ~r/^hob has no <#{unquote(name)}>: .*\. Its tags are <button>, <div>, /
      [_all, proposal] = Regex.run(~r/: (.*)\. Its tags are/, message)

      event =
        case Regex.run(~r/(on_\w+=\{...\}|phx-[a-z-]+="...")/, proposal) do
          [_all, event] -> event
          nil -> nil
        end

      if unquote(kind) == "Hob.Window",
        do: refute(proposal =~ "phx-"),
        else: refute(proposal =~ "on_")

      for [tag] <- Regex.scan(~r/<[^>]+>/, proposal) do
        written =
          @filled[tag] || String.replace(tag, ~r| ?/?>|, ~s| id="a" EVENT>A</#{element(tag)}>|)

        change = if unquote(kind) == "Hob.Window", do: "on_change={:a}", else: ~S|phx-change="a"|

        # A <form> is a <div>, and the event is its fields'.
        on = if (tag == "<div>" and event) && event =~ "click", do: fill(event), else: ""
        written = written |> String.replace("EVENT", on) |> String.replace("CHANGE", change)
        assert {:ok, tree} = compile(unquote(kind), written), written

        drawn =
          if unquote(kind) == "Hob.Window",
            do: Hob.Window.Tree.encode(tree),
            else: Hob.Element.to_payload(tree)

        assert drawn.type == tree.type
      end
    end
  end

  test "a component that hob doesn't have is refused with what there is" do
    for {written, said} <- [
          {"<.row>a</.row>", ~s(In hob, write <div class="flex">)},
          {"<.text_input />", "In hob, write <.input> of Hob.UI"},
          {"<Hob.UI.column>a</Hob.UI.column>", ~s(write <div class="flex flex-col">)},
          {"<Hob.UI.Button>a</Hob.UI.Button>", "write <.button>, or <Hob.UI.button>"},
          {"<Hob.UI.MenuItem />", "a window's menus are what menus/1 returns"},
          {"<Hob.UI.buton />", "did you mean <Hob.UI.button>?"},
          {"<Hob.UI.Overlay.wizard />", "it has dialog, dropdown_menu, popover, tooltip"}
        ] do
      assert {:error, message} = compile("Hob.Window", written)
      assert message =~ said, message
    end
  end

  test "where it isn't known who draws it, both names of an event are there" do
    message =
      assert_raise(CompileError, fn -> Hob.Template.compile("<a />", %{__ENV__ | module: nil}) end).description

    assert message =~ ~s(a <div> with on_click={...}, or phx-click="..." in a Hob.View)
  end

  test "a mistyped tag is refused with the nearest, and another of HTML with the tags there are" do
    for {name, said} <- [
          {"buton", "hob has no <buton>; did you mean <button>? Its tags are"},
          {"icon", ~s(hob has no <icon>: write <.icon name="..."> of Hob.UI. Its tags are)},
          {"bogus", "hob has no <bogus>. Its tags are"},
          {"time", "hob has no <time>. Its tags are"},
          {"col", "hob has no <col>. Its tags are"}
        ] do
      assert {:error, message} = compile("Hob.Window", "<#{name} />")
      assert String.starts_with?(message, said)
    end
  end

  defp element(tag), do: ~r/\w+/ |> Regex.run(tag) |> hd()

  defp fill(event), do: event |> String.replace("{...}", "{:a}") |> String.replace("...", "a")

  # What the compiler says, or the tree.
  defp compile(kind, template) do
    [{module, _code}] =
      Code.compile_string("""
      defmodule Hob.UI.UnknownTagTest.Probe do
        use #{kind}
        import Hob.UI, warn: false
        import Hob.UI.Overlay, warn: false

        def render(assigns), do: ~HOB|#{template}|
        def mount(_args, state), do: {:ok, state}
      end
      """)

    {:ok, module.render(%{})}
  rescue
    error in CompileError -> {:error, error.description}
  after
    :code.purge(Hob.UI.UnknownTagTest.Probe)
    :code.delete(Hob.UI.UnknownTagTest.Probe)
  end
end
