defmodule Hob.Window.CrashReportTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Hob.TestSupport.WindowGenerators
  alias Hob.Window.CrashReport

  test "scrub_process/0 leaves only what OTP and the app put there to be logged" do
    test = self()

    spawn(fn ->
      Process.put(:secret_key, "SECRET")
      Process.put(:"$process_label", :kept)
      send(self(), {:change, :password, "SECRET"})
      CrashReport.scrub_process()
      send(test, {Process.info(self(), :messages), Process.get()})
    end)

    assert_receive {{:messages, []}, [{:"$process_label", :kept}]}
  end

  test "reasons keep what locates a crash" do
    stacktrace = [{Mod, :fun, [%{a: 1}, 2], [file: ~c"mod.ex", line: 3, error_info: %{}]}]

    assert {%{exception: KeyError}, [{Mod, :fun, 2, [file: ~c"mod.ex", line: 3]}]} =
             CrashReport.reason({%KeyError{key: :b, term: %{a: 1}}, stacktrace})

    assert CrashReport.reason({:shutdown, {:closed, :by_user}}) ==
             {:shutdown, {:closed, :by_user}}

    assert CrashReport.reason({:noproc, {GenServer, :call, [self(), :get, 5]}}) ==
             {:noproc, {GenServer, :call, 3}}
  end

  # The window reduces a reason, and the coordinator does it again before it logs it.
  test "a reduced reason stays as it is" do
    stacktrace = [{GenServer, :call, [self(), :get], [file: ~c"mod.ex", line: 3]}]
    call = {GenServer, :call, [self(), :get, 5]}

    for reason <- [
          {%KeyError{key: :b}, stacktrace},
          {%RuntimeError{message: "x"}, call},
          {{%RuntimeError{message: "x"}, stacktrace}, call},
          {{:shutdown, :db_down}, call},
          {{{:shutdown, :db_down}, call}, call},
          {:shutdown, {:closed, :by_user}}
        ] do
      reduced = CrashReport.reason(reason)
      assert CrashReport.reason(reduced) == reduced
      refute reduced == :redacted
    end

    # Not a call, so the number is data, however small.
    for number <- [123, 4111] do
      assert CrashReport.reason({:card, {:visa, :number, number}}) ==
               {:card, {:visa, :number, :redacted}}
    end
  end

  # The coordinator formats any reason a window ends with, so raising on one would take
  # every window down.
  property "no reason, whatever its shape, leaks a secret or makes the report itself fail" do
    check all(
            secret <- WindowGenerators.secret(),
            reason <- WindowGenerators.holding(secret),
            kind <- member_of([:error, :exit, :throw])
          ) do
      stacktrace = [{Mod, :fun, [reason], [file: ~c"mod.ex", line: 1]}]

      outputs = [
        CrashReport.format(reason),
        CrashReport.format({reason, stacktrace}),
        CrashReport.format_caught(kind, reason, stacktrace),
        CrashReport.format(CrashReport.caught(kind, reason, stacktrace)),
        inspect(CrashReport.reason(reason), limit: :infinity)
      ]

      for output <- outputs, do: refute(output =~ secret)
    end
  end

  property "outside production no reason, whatever its shape, makes the report itself fail" do
    CrashReport.show_reasons(true)

    check all(
            secret <- WindowGenerators.secret(),
            reason <- WindowGenerators.holding(secret),
            kind <- member_of([:error, :exit, :throw])
          ) do
      assert CrashReport.reason(reason) == reason
      assert is_binary(CrashReport.format(reason))

      # The arguments end up in a stacktrace, and what can't be printed there falls back.
      stacktrace = [{Mod, :fun, [reason], [file: ~c"mod.ex", line: 1]}]
      assert is_binary(CrashReport.format({reason, stacktrace}))
      assert is_binary(CrashReport.format_caught(kind, reason, stacktrace))
      assert is_binary(CrashReport.format(CrashReport.caught(kind, reason, stacktrace)))
      assert CrashReport.reasons_shown?()
    end
  end

  property "a window's name keeps nothing in production that a person can have typed" do
    check all(
            secret <- WindowGenerators.secret(),
            name <- one_of([constant(secret), WindowGenerators.holding(secret)])
          ) do
      refute inspect(CrashReport.name(name), limit: :infinity) =~ secret
    end

    assert CrashReport.name(:main) == :main
    assert CrashReport.name({:details, 7}) == {:details, :redacted}

    CrashReport.show_reasons(true)
    assert CrashReport.name({:details, 7}) == {:details, 7}
    assert CrashReport.message({:click, {:delete, 7}, %{}}) == {:click, {:delete, 7}, :redacted}
  end

  property "a message keeps its tag and never its payload" do
    check all(
            secret <- WindowGenerators.secret(),
            payload <- one_of([WindowGenerators.holding(secret), boolean(), atom(:alphanumeric)])
          ) do
      assert CrashReport.message({:change, :field, payload}) == {:change, :field, :redacted}
      assert CrashReport.message({:custom, payload, payload}) == {:custom, :redacted, :redacted}
      refute inspect(CrashReport.message(payload), limit: :infinity) =~ secret

      status = %{
        state: payload,
        message: {:change, :field, payload},
        reason: payload,
        queue: [payload, {:click, :save, payload}],
        log: [payload]
      }

      assert %{state: %{safe: true}, message: {:change, :field, :redacted}} =
               redacted = CrashReport.format_status(status, %{safe: true})

      refute inspect(redacted, limit: :infinity) =~ secret
    end
  end
end
