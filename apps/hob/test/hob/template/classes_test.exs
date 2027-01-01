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

  test "it is found on controls and slots too, and the element keeps it" do
    assert warnings(~S|<Hob.UI.button id="a" label="A" class="nope" />|) =~ "no class nope"

    assert warnings(~S"""
           <Hob.UI.Overlay.popover id="a" label="A"><:trigger>a</:trigger><:content class="nope">a</:content></Hob.UI.Overlay.popover>
           """) =~ "no class nope"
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
    env = %{__ENV__ | file: "probe.ex", versioned_vars: %{{:assigns, nil} => 1}}
    capture_io(:stderr, fn -> Hob.Template.compile(template, env, line: 10) end)
  end
end
