# On Windows the library says that it knows the display's scale

- Date: 2026-12-30
- Status: accepted
- Source: #40

## Context

Windows asks a program whether it can draw at the scale of the display (125 %, 150 %, ...). One that
says nothing is drawn at 100 % and stretched: every hob window was blurry on such a display. A program
normally says it in the manifest inside its `.exe`. hob is a library in `erl.exe`, whose manifest
doesn't mention it, and GPUI leaves it to the app.

## Decision

hob says it when it starts, before the first window: `SetProcessDpiAwarenessContext` with
`PER_MONITOR_AWARE_V2`, or `PER_MONITOR_AWARE` on a Windows from before V2 (1703, so Server 2016). If the
program has said something already, Windows refuses, and hob keeps that without a word: whoever
packaged the app decided it.

Turned down: leaving it to the packaging. It would be right only in apps whose `.exe` was changed, and
never while developing.

## Consequences

- It holds for the whole process, so also for windows other libraries in it make later. A window made
  before hob's first one (by `:wx`, say) keeps the awareness it has, beside hob's.
- Displays can have different scales now, so the same point can be on two of them. Code that turns
  points into pixels has to use the scale of the display it means.
- The tests on GitHub's Windows machine (`windows-agent.yml`) ask Windows for the awareness of a real
  window and drive one on a display at 150 %. No test has two displays of different scales.
