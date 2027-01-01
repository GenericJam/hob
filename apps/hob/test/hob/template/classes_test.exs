defmodule Hob.Template.ClassesTest do
  # Reads what the compiler and the log print, and sets the application's policy.
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO
  import ExUnit.CaptureLog

  setup do
    policy(nil)
    on_exit(fn -> policy(nil) end)
  end

  test "the compiler warns of a class hob doesn't know, at its line, with the words of the log" do
    warned = warnings(~s|<div\n  class="p-4\n    z-10 flx" />|)

    assert warned =~ "hob has no class z-10: what has to lie on top goes into a <layer>"
    assert warned =~ "hob has no class flx; did you mean flex?"
    assert warned =~ "probe.ex:12"

    policy(:warn)
    element = %Hob.Element{type: :div, attrs: [class: "p-4 z-10"]}
    logged = capture_log(fn -> Hob.Element.to_payload(element) end)
    assert logged =~ "hob has no class z-10: what has to lie on top goes into a <layer>"
  end

  test "every text that is a class is looked at, and no other" do
    for written <- [
          ~S|{["p-4", "nope"]}|,
          ~S|{["p-4", [@on && "nope"]]}|,
          ~S({[@on || "nope", nil, false]}),
          ~S|{if(@on, do: "p-4", else: "nope")}|,
          ~S|{if @on do "nope" end}|,
          ~S|{case @on do "other" -> "nope"; _ -> nil end}|,
          ~S|{cond do @on == "other" -> "nope" end}|,
          ~S|{["p-4"] ++ ["nope"]}|,
          ~S|{~w(p-4 nope)}|,
          ~S|"nope"|
        ] do
      warned = warnings("<div class=#{written} />")
      assert warned =~ "hob has no class nope", written
      assert length(String.split(warned, "hob has no class")) == 2, written
    end

    for written <- [
          ~S|{@nope}|,
          ~S|{"nope-#{@on}"}|,
          ~S|{"no" <> "pe"}|,
          ~S|{pick("nope")}|,
          ~S|{%{"nope" => "nope"}[@on]}|,
          ~S|{if(@on == "nope", do: "p-4")}|,
          ~S|{["p-4", nil, ""]}|,
          ~S|""|
        ],
        do: assert(warnings("<div class=#{written} />") == "", written)
  end

  test "the warning points at the class, and says it once" do
    for {template, line, column} <- [
          {~S|<div id="a" class="p-4 nope nope" />|, 10, 24},
          {~S|<div class={["p-4", "nope"]} />|, 10, 22},
          {~S|<div class={["p-4",\n  "flex nope"]} />|, 11, 9},
          {~S|<div class={~w(p-4 nope)} />|, 10, 20},
          {~S|<div class="p-4\n  nope" />|, 11, nil}
        ] do
      template = String.replace(template, "\\n", "\n")
      {_compiled, warned} = Code.with_diagnostics(fn -> compile(template) end)

      assert [%{severity: :warning, message: "hob has no class nope", position: at}] = warned
      assert at == if(column, do: {line, column}, else: line)
    end
  end

  test "a space that isn't one to Tailwind belongs to the class" do
    assert warnings("<div class=\"nope\u2003 p-4\" />") =~ "no class nope"
  end

  test "the compiler's own warnings of the expression come once" do
    template = "<div class={if @on, do: to_string('p-4')} />"
    {_compiled, warned} = Code.with_diagnostics(fn -> compile(template) end)
    assert length(warned) == 1
  end

  test "on an app's own component `class` may be anything" do
    for written <- [~S|"wide"|, ~S|{["wide"]}|, ~S|{if @on, do: "wide"}|] do
      assert warnings("<.card class=#{written} />") == ""
      assert warnings("<.card><:row class=#{written} /></.card>") == ""
    end
  end

  test "it is found on controls and slots too" do
    assert warnings(~S|<Hob.UI.button id="a" label="A" class="nope" />|) =~ "no class nope"

    assert warnings(~S"""
           <Hob.UI.Overlay.popover id="a" label="A"><:trigger>a</:trigger><:content class="nope">a</:content></Hob.UI.Overlay.popover>
           """) =~ "no class nope"
  end

  test "a class that makes an element scroll is refused where it does nothing" do
    for {template, said} <- [
          {~S|<text class="overflow-y-auto">a</text>|,
           "overflow-y-auto does nothing on a <text>"},
          {~S|<Hob.UI.virtual_list id="a" label="A" class="overflow-auto" />|,
           "does nothing on a <Hob.UI.virtual_list>: it scrolls by itself"},
          {~S|<Hob.UI.sidebar id="a" class={["p-2", "overflow-y-auto"]} />|,
           ~s(put what is in it into a <div class="overflow-y-auto">)},
          {~S|<Hob.UI.Overlay.dialog id="a" title="A"><:content class="overflow-y-auto">a</:content></Hob.UI.Overlay.dialog>|,
           ~s(a <:content>: put what is in it into a <div class="overflow-y-auto">)}
        ],
        do: assert(warnings(template) =~ said)

    for template <- [
          ~S|<div class="overflow-y-auto" />|,
          ~S|<list class="overflow-auto" />|,
          ~S|<Hob.UI.field label="A" class="overflow-y-auto"><div /></Hob.UI.field>|
        ],
        do: assert(warnings(template) == "", template)
  end

  test "config :hob, :unknown_classes has the last word" do
    policy(:keep)
    assert warnings(~S|<div class="nope" />|) == ""

    policy(:error)

    assert_raise CompileError, ~r/probe.ex:10: hob has no class nope/, fn ->
      warnings(~S|<div class="nope" />|)
    end
  end

  defp policy(nil), do: Application.delete_env(:hob, :unknown_classes)
  defp policy(policy), do: Application.put_env(:hob, :unknown_classes, policy)

  defp warnings(template) do
    capture_io(:stderr, fn -> compile(template) end)
  end

  defp compile(template) do
    env = %{__ENV__ | module: nil, file: "probe.ex", versioned_vars: %{{:assigns, nil} => 1}}
    Hob.Template.compile(template, env, line: 10)
  end

  # For `<.card>`: the templates here are compiled, and not run.
  def card(assigns), do: assigns
end
