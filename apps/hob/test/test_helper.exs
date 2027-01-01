# What can't run here is left out: `:unix` needs a shell, signals, `ps`, process groups or links, `:windows`
# is about what only Windows does, `:python` needs a Python 3, and `:matplotlib` one that has it.
# HOB_TEST_PYTHON=/path/to/python names another.
windows? = match?({:win32, _}, :os.type())
name = System.get_env("HOB_TEST_PYTHON", "python3")
python = System.find_executable(name)

unless python || windows? do
  IO.puts("Found no #{name}: the tests that run a Python program are left out (HOB_TEST_PYTHON)")
end

matplotlib? =
  not windows? and python != nil and
    match?({_output, 0}, System.cmd(python, ["-c", "import matplotlib"], stderr_to_stdout: true))

left_out = [
  e2e: true,
  unix: windows?,
  windows: not windows?,
  python: is_nil(python),
  matplotlib: not matplotlib?
]

ExUnit.start(exclude: for({tag, true} <- left_out, do: tag))
