# The surface tests with matplotlib need a Python that has it: HOB_TEST_PYTHON=/path/to/python.
python = System.get_env("HOB_TEST_PYTHON", "python3")
{_output, status} = System.cmd(python, ["-c", "import matplotlib"], stderr_to_stdout: true)

ExUnit.start(exclude: if(status == 0, do: [:e2e], else: [:e2e, :matplotlib]))
