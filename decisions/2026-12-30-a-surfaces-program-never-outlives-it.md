# A surface's program never outlives it, and sends one picture at a time

- Date: 2026-12-30
- Status: accepted; tested on Linux only. **Untested on Windows:** the tests are left out there
- Extends: 2026-12-30-plugins-and-surfaces.md

## Context

`Hob.Surface.Program` runs an outside program, often a Python script, that fills a region of a
window. A program doesn't notice when the BEAM is killed: without help it went on running. And the
BEAM doesn't slow a program down: it takes in whatever is written. One that wrote without end
took 480 MB, and one that logged without end 1.26 GB.

## Decision

- **A guard goes with each program:** a small shell script that waits for its own input to end and
  then kills the program and its children. That input ends when the window closes or crashes, and
  when the BEAM is killed. Every kill goes this way, so nothing is left that only runs in an
  emergency. On a normal close the program is asked first and has a second.
- **One picture at a time.** The program sends one only when told to, after the last was taken. One
  that wasn't asked for is refused, and the program is started again.
- Everything else a program can send has a limit too, checked before it is kept.

Turned down: trusting the program to end when its input does. One that hangs never reads it.

## Consequences

- A slow display slows the program down, and nothing queues.
- On Windows there is a gap of well under a millisecond between a program's start and the guard
  hearing of it. (Corrected on 2026-12-31: this said so of every system. On Linux and macOS a program
  waits for its guard, but a surface that ended within milliseconds of its start could still leave
  one running, because the program had no process group yet. It is killed by itself now.)
- On Windows the guard uses `cmd` and `taskkill`. That is written and has never run: the tests of a
  surface's program need signals, `ps` and process groups, so they are left out there.
- On a Mac the same code as on Linux is meant to work. It hasn't been tried.
