"""Draws one plain colour and does what the app's messages say. For the tests."""

import ctypes
import os
import sys
import time

import hob_surface

colour = [255, 0, 0, 255]
surface = hob_surface.connect(label="Parrot", state="red")

for event in surface.events():
    if event["type"] == "draw":
        surface.show(bytes(colour) * (surface.width * surface.height))
        continue
    if event["type"] != "message":
        surface.send(event)
        continue
    match_, *rest = event["data"]
    if match_ == "echo":
        surface.send(rest[0])
    elif match_ == "colour":
        colour = rest
        surface.describe(state="another colour")
        surface.redraw()
    elif match_ == "print":
        print(rest[0])
        print(rest[1], file=sys.stderr)
    elif match_ == "error":
        surface.error(rest[0])
    elif match_ == "raise":
        raise RuntimeError(rest[0])
    elif match_ == "finish":
        surface.show(b"\x07" * 16, 2, 2)
        surface.show(b"\x08" * 16, 2, 2)
        break
    elif match_ == "burst":
        for number in range(1, rest[0] + 1):
            surface.show(bytes([number]) * 16, 2, 2)
    elif match_ == "sleep":
        time.sleep(rest[0])
    elif match_ == "hang":
        surface.send("hanging")
        # Holds the interpreter's lock, so that no thread of the program runs either.
        ctypes.PyDLL(None).sleep(1000)
    elif match_ == "crash":
        ctypes.string_at(0)
    elif match_ == "children":
        try:
            os.waitpid(-1, os.WNOHANG)
            surface.send("some")
        except ChildProcessError:
            surface.send("none")
    elif match_ == "child":
        import subprocess

        child = subprocess.Popen(["sleep", "1000"])
        surface.send({"child": child.pid, "self": os.getpid()})
