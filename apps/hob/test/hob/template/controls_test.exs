defmodule Hob.Template.ControlsTest.Dials do
  @moduledoc "The controls of a package."
  alias Hob.Template.Control

  @behaviour Control

  @impl Control
  def __controls__ do
    %{
      gauge: %Control{
        attributes: [:id, :label, :value, :max, :on_change],
        required: [:id, :label, :on_change],
        label_between_tags: true
      },
      lamp: %Control{attributes: [:id, :colour], required: [:id]},
      panel: %Control{
        attributes: [:id],
        slots: [
          head: %Control{once: true},
          row: %Control{attributes: [:value], required: [:value]}
        ],
        required_slots: [:row],
        inside: :none
      }
    }
  end

  def gauge(assigns), do: assigns
  def lamp(assigns), do: assigns
  def panel(assigns), do: assigns
  def helper(assigns), do: assigns
end

defmodule Hob.Template.ControlsTest do
  use ExUnit.Case, async: true

  alias Hob.Template.ControlsTest.Dials

  import Dials

  test "what is right compiles, called by an import or by its module" do
    for template <- [
          ~S|<.gauge id="a" label="A" value={1} on_change={:a} class="p-4" style={[]} />|,
          ~S|<Dials.gauge id="a" on_change={:a}>A</Dials.gauge>|,
          ~S|<Dials.gauge id="a" on_change={:a}>{@label}</Dials.gauge>|,
          ~S|<.gauge :for={a <- [1]} :key={a} label="A" on_change={:a} />|,
          ~S|<.panel><:row value={1}>A</:row><:head class="p-4">B</:head></.panel>|,
          ~S|<.panel><:row :for={a <- [1]} :if={a} value={a} /></.panel>|,
          ~S|<.panel row={@row} head={@head} />|,
          ~S|<.gauge id="a" label="A" phx-change="a" />|,
          ~S|<.gauge id="a" label={@label} on_change={:a}>A</.gauge>|,
          ~S|<.gauge id="a" label={nil} on_change={:a}>A</.gauge>|,
          ~S|<.gauge id="a" label="A" on_change={@on} phx-change={@phx} />|,
          ~S|<.gauge id="a" label="A" on_change={:a}>{@more}</.gauge>|,
          ~S|<.panel>{@rest}<:row value={1} /><:row value={2} /></.panel>|,
          ~S|<.panel><text :if={@b}>b</text><:row value={1} /></.panel>|,
          ~S|<.panel><.helper /><:row value={1} /></.panel>|,
          ~S|<.panel><:head :if={@a} /><:head :else /><:row value={1} /></.panel>|,
          ~S|<.helper anything={1} on_file_read={2} />|
        ],
        do: assert(compile(template) == nil)
  end

  test "a wrong name says where it is, or what may be meant" do
    for {template, message} <- [
          {~S|<.gauge id="a" label="A" on_change={:a} colour="red" />|,
           "a <.gauge> has no colour. It is on: <.lamp>"},
          {~S|<Dials.lamp id="a" label="A" />|,
           "a <Dials.lamp> has no label. It is on: <Dials.gauge>"},
          {~S|<.gauge id="a" label="A" on_chnge={:a} />|,
           "a <.gauge> has no on_chnge; did you mean on_change?"},
          {~S|<.lamp id="a" wattage={5} />|,
           "a <.lamp> has no wattage. It has class, colour, id, style"},
          {~S|<.lamp id="a" data-testid="a" />|, "A test finds an element by its id"},
          {~S|<.lamp id="a" phx-value-id="a" />|, "Put the value in the event"},
          {~S|<.panel><:row value={1} max={2} /></.panel>|, "a <:row> of <.panel> has no max"},
          {~S|<.panel><:rows value={1} /></.panel>|,
           "a <.panel> has no <:rows>; did you mean <:row>?"},
          {~S|<.lamp id="a"><:row /></.lamp>|, "a <.lamp> has no <:row>. It takes none"}
        ],
        do: assert(compile(template) =~ message)
  end

  test "what is missing is told at once" do
    assert compile(~S|<.gauge value={1} />|) ==
             "a <.gauge> needs id, label and on_change or phx-change"

    assert compile(~S|<.gauge id="a" on_change={:a}> </.gauge>|) == "a <.gauge> needs label"
    assert compile(~S|<.panel id="a" />|) == "a <.panel> needs <:row>"
    assert compile(~S|<.panel><:row /></.panel>|) == "a <:row> of <.panel> needs value"
  end

  test "what the template alone shows to be wrong is said, and nothing else" do
    for {template, message} <- [
          {~S|<.gauge id="a" label="A" on_change={:a} phx-change="a" />|,
           "a <.gauge> has both on_change and phx-change; give it one"},
          {~S|<.gauge id="a" label="A" on_change={:a}>A {@b}</.gauge>|,
           "a <.gauge> has label= and text between its tags; give it one"},
          {~S|<.panel>text<:row value={1} /></.panel>|,
           "a <.panel> shows nothing beside its slots. It has <:head>, <:row>"},
          {~S|<.panel><text>a</text><:row value={1} /></.panel>|,
           "shows nothing beside its slots"},
          {~S|<.panel><:head /><:row value={1} /><:head /></.panel>|,
           "a <.panel> takes one <:head>"}
        ],
        do: assert(compile(template) =~ message)
  end

  test "directives and children have words of their own" do
    for template <- [
          ~S|<.gauge id="a" label="A" on_change={:a} :iff={@b} />|,
          ~S|<.panel><:row value={1} :iff={@b} /></.panel>|
        ],
        do: assert(compile(template) =~ "unknown Hob template directive :iff; supported: :if,")

    assert compile(~S|<.panel><:row :let={x} value={1}>{x}</:row></.panel>|) =~
             "hob has no :let. What stands in a slot sees the variables around it"

    assert compile(~S|<.lamp id="a" children={@children} />|) ==
             "a <.lamp> has no attribute children. Put {@children} between the tags"
  end

  test "the error stands at the attribute" do
    error =
      assert_raise CompileError, fn ->
        Hob.Template.compile("<.lamp\n  id={1}\n  wattage={5}\n/>", env())
      end

    assert error.line == env().line + 2
  end

  defp compile(template) do
    Hob.Template.compile(template, env())
    nil
  rescue
    error in CompileError -> error.description
  end

  defp env do
    assigns = %{}
    _used = assigns
    _also = &helper/1

    # No module: an async test may run while its own is still being closed, and a template looks into it.
    %{__ENV__ | line: 1, module: nil}
  end
end
