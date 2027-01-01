# Surfaces: a region that another program draws

A surface is a region of a window that hob doesn't draw itself. `Hob.Surface` says what fills
one, and `Hob.Surface.Program` is the first: an outside program, in Python for example.

## A script

```python
import hob_surface

surface = hob_surface.connect(label="Red square", state="A plain red square")
for event in surface.events():
    if event["type"] == "draw":
        surface.show(b"\xff\x00\x00\xff" * (surface.width * surface.height))
```

`import hob_surface` works because hob runs the script; there is nothing to install. "draw" comes
when a picture is needed: at first, after the size or theme changed, and after `surface.redraw()`.
For something that moves, `surface.events(fps=60)` brings it 60 times a second, less often when the
display is slower, and never while the region is out of sight.

- `surface.width` and `height` are in device pixels, and `surface.scale` says how many make a point.
- `show(picture)` takes four bytes a pixel, RGBA; `format="jpeg"` and `"bgra"` work too. With numpy
  there is `show_array(array)`, and with matplotlib `show_figure(figure)`.
- Pointer, wheel, key, focus and size events come from the same loop. The module lists them all.
- `describe(state)` says in words what is shown. Nobody else can: a screen reader sees no pixels.

Come back to the loop within ten seconds (`:timeout`), or the program is taken for hung and killed.
`print` is safe; it goes to the app's log, as errors do.

`priv/python/examples` has a test picture and a live plot.

## In the app

```elixir
alias Hob.Surface
alias Hob.Surface.Program

{:ok, stream} = Hob.Stream.open("plot")

{:ok, plot} =
  Program.start_link(
    script: Application.app_dir(:my_app, "priv/plot.py"),
    label: "Revenue",
    to: &Hob.Stream.push(stream, &1, &2)
  )

Program.tell(plot, {:resize, Surface.geometry(640, 360, 2.0)})
Program.tell(plot, {:theme, :dark})
```

```elixir
<img raster={Hob.ResourceRef.new("plot", :raster)} label="Revenue" class="w-[640px] h-[360px]" />
```

`:to` gets every picture, and the program sends the next one when it returns. Any function of a
frame's bytes and layout will do, so a test can collect them. Here they go to a stream, which any
window shows by its name.

There is no `<surface>` element yet that does this and tells the program its size, the pointer and the
keys. A window has to `tell/2` it.

The process that starts a surface is told `{:hob_surface, plot}` once, and asks what happened:

```elixir
def handle_info({:hob_surface, plot}, socket) do
  {:noreply, Enum.reduce(Program.drain(plot), socket, &plot_event/2)}
end

# Every run starts from nothing, so send the data each time.
defp plot_event({:status, :running}, socket) do
  Program.send_message(socket.assigns.plot, socket.assigns.values)
  socket
end

defp plot_event({:message, message}, socket), do: assign(socket, :picked, message)
defp plot_event(_other, socket), do: socket
```

A program that crashes, hangs or sends nonsense is started again, three times a minute at most, and
its last picture stays on screen. `Program.describe/1` gives the label and state, and says when it
isn't running; `Program.info/1` has the details. A script that comes to its end has finished, and
isn't started again.

The program ends when the window's process does, and is killed if it doesn't within a second.

An app that others install has to bring its own Python: pass it as `:python`.

## Another language

`program: "path/to/program"` runs anything that speaks this over standard input and output. All
numbers are big-endian. A packet is `HBS1`, a type byte, three zero bytes, a 32-bit length and that
many bytes.

| From the program | Type | Payload |
|---|---|---|
| hello, first of all | 1 | `{"versions": [1], "label": "...", "state": "..."}` |
| done | 2 | the 32-bit number of the sync it answers |
| frame | 3 | format (1 RGBA, 2 BGRA, 3 JPEG), three zero bytes, 32-bit width, height and stride (0: no padding), then the picture |
| describe | 4 | `{"label": "...", "state": "..."}`, either or both |
| message | 5 | any JSON |
| error | 6 | text |
| log | 7 | text |
| bye | 8 | nothing |

| To the program | Type | Payload |
|---|---|---|
| hello | 129 | `{"version": 1, "max_frame_bytes": ..., "max_message_bytes": ...}` |
| event | 130 | `{"type": "resize", ...}` and so on |
| message | 131 | any JSON |
| sync | 132 | a 32-bit number |
| ready | 133 | nothing |
| close | 134 | nothing |

- Send one frame after each ready, and none without.
- Answer each sync with done once everything before it is handled. No answer means hung.
- Before ending, send bye and wait for close. On Windows the last packets and the exit status can
  be lost otherwise.
- Text for the log may be left out when there is much of it. Anything else too much is refused.
- End at close, and at the end of the input.
- A wrong or unasked packet gets the program killed.
