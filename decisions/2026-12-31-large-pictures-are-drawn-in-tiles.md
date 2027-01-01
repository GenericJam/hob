# Large pictures are drawn in tiles

- Date: 2026-12-31
- Status: accepted
- Source: hob#107, measured (numbers below)

## Context

One thread draws all windows. What it draws for the first time it also copies to the graphics card,
and GPUI does that with a picture in one piece. Seen from a second window, a picture at its full size
held up everything for 73 ms at 12 megapixels, 146 ms at 25 and 254 ms at 48. CaraScan shows pages of
25 megapixels and more.

A faster card doesn't help. The same copies and calls, in a small program without a window, took 104 ms
of the thread on an Intel Iris Xe, 90 ms on an NVIDIA RTX 3050 Ti and 100 ms with Lavapipe. The card
itself needed 5 to 8 ms more. The time is the processor's, which copies the pixels three times.

## Decision

**A picture longer or wider than 1024 pixels is kept and drawn in tiles of at most that size** (`picture_tiles.rs`).
Each of its sizes is cut when the picture is made, off the thread that draws.

- **Something is there at once.** The first frame draws the picture from its largest size that is one
  tile. A tile takes its place when it is uploaded. While somebody zooms, the tiles of the size before
  stand in, if they cover the place.
- **Nothing is drawn twice.** Each pixel of the screen is drawn from one image, so a picture with clear
  parts looks the same throughout.
- **Uploads get about 4 ms of a frame, for all windows together.** Their time is measured as they run.
  A tile that takes longer is paid for by the frames after it.
- **The middle of what is seen comes first.** Each frame asks anew for what it misses, so a tile that
  was scrolled past is forgotten before it is uploaded.
- **No frame is asked for once all is sharp.**
- **Two tiles meet where the picture is on a whole pixel of the screen.** GPUI draws whole pixels of an
  image on whole pixels of the screen. Each tile has 16 more around it, and of the 31 places around a
  seam the nearest fit is taken, the same for both tiles. Where a scale has no good one, as at 2.0004,
  a tile lies up to half a pixel beside where the whole picture would. Both sides do alike, so there
  is no step.
- **A capture is sharp.** For screenshots, the inspector's pictures and visual tests the window is
  drawn once with all tiles it misses, however long that takes. Otherwise they would differ from run
  to run. To wait for its frames didn't do: a minimized window draws none.
- **A large picture's memory is given back by another thread,** one for all pictures. The thread that
  draws is often the last to let go, and 250 MB took it 30 ms.

Turned down:

- **Dropping the two needless copies in GPUI.** It leaves 20 to 30 ms for 25 megapixels, and only on
  Linux. It would help `Hob.Raster` and streams, which aren't drawn in tiles.
- **Another thread for the upload.** It needs a new call in GPUI and work in three renderers. And wgpu
  locks: while another thread uploaded 25 megapixels this one waited 23 to 30 ms, or 3 to 21 when the
  other filled a buffer of its own.
- **One texture, filled in strips.** Also a change in three renderers, and all of the picture goes to
  the card though a window sees a tenth of it.

## Consequences

- Nothing changed in how GPUI draws, and the same code runs on macOS and Windows. Our copy of it has one
  new question, `Window::largest_rounded_clip`.
- The card has what is seen. GPUI keeps up to 64 MB for each window of what was seen before.
- Corners rounder than half a tile, as of a photo in a large circle, can't be drawn in tiles. Such a
  picture goes to the card in one piece, as before, and keeps a second copy of its pixels.
- Making a picture takes longer, as each size is copied into its tiles: about 145 ms for 25 megapixels
  from a `Hob.Raster`, where it was 92 to 119. That is off the thread that draws.
- A picture in tiles takes about 6 % more memory for what the tiles have around them.
- Measured on Linux under Xvfb with Lavapipe, a new picture at full size in a window of 1000 by 800:

  | | 12 MP | 25 MP | 48 MP |
  |---|---|---|---|
  | longest wait seen from another window, in one piece | 73 ms | 146 ms | 254 ms |
  | the same in tiles, median of 7, twice | 10 to 11 ms | 11 to 12 ms | 10 to 14 ms |
  | frames until it is sharp | 4 to 5 | 3 | 3 |

  A few of the single runs took longer than a frame at 60 a second, 35 ms at most, on a machine
  that was busy with other work. In how many milliseconds a picture is sharp on a real screen wasn't
  measured: Xvfb drew about 20 frames a second.
