"""Writes 16 MB to standard error, and then ends as it should. For the tests."""

import sys

import hob_surface

surface = hob_surface.connect(label="Noisy")
for _ in range(500):
    sys.stderr.write("y" * 99 + "\n" + "z" * 32_667 + "\n")
