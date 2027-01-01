# A stream has a name, and ends with its camera

- Date: 2026-12-31
- Status: accepted. Goes with `2026-12-31-a-picture-is-a-value.md`
- Source: hob#64; read in CaraScan (`camera.ex`)

## Context

Under `Hob.Runtime` a stream belonged to the runtime, which kept its handle and watched its owner. The
windows of `Hob.Windows` have no such thing above them, and a camera has nothing to do with any one
window: two can show it, and it goes on when one closes.

A picture is a value. A stream could be one too, and the camera's process would send it to the windows.
But then each window has to be told again when the camera's process was restarted, and every window
that opens later has to ask.

## Decision

**`Hob.Stream.open/2` opens a stream by name for all windows, and it ends with the process that opened
it,** or with the one given as `:owner`. A window shows the name (`Hob.ResourceRef.new("camera",
:raster)`) and does nothing else.

- **A camera process that crashes** takes its stream along. The next one opens it again in `init/1`,
  with the same name, and every window shows it. In between they draw a grey box, not the last frame:
  one that stands still would pass for a live picture.
- **A window that crashes** changes nothing. The frames don't go through its process, so the picture
  even moves on while the next process starts.
- **Opening a name that is open replaces that stream.** The old handle is `:closed` from then on.
- **The owner is watched by the native side.** There is no process for the streams that could be missing
  or hold up a frame.
- **Nothing is decoded while no window shows the stream.** The latest frame waits. This is so under
  `Hob.Runtime` too, where a camera behind a closed page went on costing what the decoding costs.

Turned down: a stream that belongs to the window that shows it. CaraScan's camera outlives its window's
views, and the window's process would stand between the camera and the screen.

## Consequences

- Names are the app's, one set for all its windows. A package that opens a stream should put its own
  name in front.
- A name with a typing mistake is a grey box and one line in the log.
- Each frame is still copied: converted once, and handed to the graphics card once for each window. A
  surface shared with the graphics card (hob#20) can take the place of that behind the same name.
