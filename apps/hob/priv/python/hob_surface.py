"""Draws in a region of a hob window. Python 3.9 or later, standard library only.

    import hob_surface

    surface = hob_surface.connect(label="Red square")
    for event in surface.events():
        if event["type"] == "draw":
            surface.show(b"\\xff\\x00\\x00\\xff" * (surface.width * surface.height))

hob runs a script with this file, which makes `import hob_surface` work in it:

    python hob_surface.py [--send-stderr] script.py [arguments]

What may surprise you:

- Standard output carries the packets. The script's own is turned into standard error, which goes
  to the app's log, so `print` is safe. Standard input is empty for the script.
- The loop over `events()` has to come round. A program that is busy for longer than the surface's
  timeout is taken for hung and is killed, so long work belongs in a thread.
- `events()` ends when the window closes. The script then has a second to finish.
"""

import json
import os
import struct
import sys
import threading
import time

VERSION = 1

_MAGIC = b"HBS1"
_HELLO, _DONE, _FRAME, _DESCRIBE, _MESSAGE, _ERROR, _LOG, _BYE = range(1, 9)
_TO_HELLO, _TO_EVENT, _TO_MESSAGE, _TO_SYNC, _TO_READY, _TO_CLOSE = range(129, 135)
_FORMATS = {"rgba": 1, "bgra": 2, "jpeg": 3}
_MAX_TEXT = 64 * 1024
_TIME_TO_FINISH = 1.0

_pipe = None
_surface = None


class _Pipe:
    """Packets over two file descriptors. Any thread may write."""

    def __init__(self, source, target):
        self._source = source
        self._target = target
        self._lock = threading.Lock()

    def write(self, kind, *parts):
        """Writes one packet, or returns False when nobody reads any more."""
        parts = [memoryview(part).cast("B") for part in parts]
        length = sum(len(part) for part in parts)
        header = struct.pack(">4sB3xI", _MAGIC, kind, length)
        with self._lock:
            try:
                for part in (memoryview(header), *parts):
                    while len(part):
                        part = part[os.write(self._target, part) :]
                return True
            except OSError:
                return False

    def read(self):
        """The next packet as (kind, payload), or None at the end."""
        header = self._exactly(12)
        if header is None:
            return None
        magic, kind, length = struct.unpack(">4sB3xI", header)
        if magic != _MAGIC:
            return None
        payload = self._exactly(length)
        return None if payload is None else (kind, payload)

    def _exactly(self, count):
        chunks = []
        while count:
            try:
                chunk = os.read(self._source, min(count, 1 << 20))
            except OSError:
                return None
            if not chunk:
                return None
            chunks.append(chunk)
            count -= len(chunk)
        return b"".join(chunks)


class Surface:
    """The region, from `connect`. Its fields are the state after the last event taken.

    `width` and `height` are the size of a picture that fits, in device pixels; `scale` is how many
    of them make one logical point. `theme` is "light" or "dark".
    """

    def __init__(self, pipe, limits):
        self.width = 0
        self.height = 0
        self.scale = 1.0
        self.visible = True
        self.theme = "light"
        self.focused = False
        self._pipe = pipe
        self._max_frame = limits["max_frame_bytes"]
        self._max_message = limits["max_message_bytes"]
        self._changed = threading.Condition()
        self._incoming = []  # Events until the next sync.
        self._batch = None  # (number, events): complete, not yet taken.
        self._ready = False
        self._latest = None  # A picture waiting until it may be sent.
        self._dirty = True
        self._closed = False
        self._status = 0
        threading.Thread(target=self._read, name="hob_surface", daemon=True).start()

    # For the script.

    def events(self, fps=None):
        """Yields what happens, as dicts with a "type", until the window closes.

        - "draw": show a picture now. Comes `fps` times a second or, without `fps`, whenever the
          size or theme changed, the region became visible, or `redraw` was called. It waits until
          the last picture was taken, and doesn't come while there is nothing to draw on.
        - "resize", "visible", "theme", "focus": the surface's fields have changed.
        - "pointer": "phase" ("move", "down", "up", "enter", "leave"), "x", "y", "button",
          "modifiers". "wheel": "x", "y", "dx", "dy", "modifiers". Positions are in the picture's
          pixels, wheel distances in logical points.
        - "key": "phase" ("down", "up"), "key", "text", "repeat", "modifiers".
        - "message": "data", what the app sent.
        """
        next_draw = time.monotonic()
        while True:
            with self._changed:
                while not self._closed and self._batch is None:
                    delay = self._draw_in(fps, next_draw)
                    if delay is not None and delay <= 0:
                        break
                    self._changed.wait(delay)
                if self._closed:
                    return
                batch, self._batch = self._batch, None
            if batch is not None:
                number, events = batch
                for event in events:
                    yield self._apply(event)
                self._pipe.write(_DONE, struct.pack(">I", number))
            with self._changed:
                delay = self._draw_in(fps, next_draw)
                if delay is None or delay > 0 or self._closed:
                    continue
                self._dirty = False
            if fps:
                next_draw = max(next_draw + 1 / fps, time.monotonic())
            yield {"type": "draw"}

    def redraw(self):
        """Asks for a "draw" event. Several before it comes make one."""
        with self._changed:
            self._dirty = True
            self._changed.notify_all()

    def show(self, picture, width=None, height=None, stride=0, format="rgba"):
        """Shows a picture: bytes, or anything with the bytes of one.

        Raw pictures ("rgba", "bgra") are four bytes a pixel and as large as the surface unless
        `width` and `height` say otherwise; `stride` is the bytes from one row to the next when rows
        are padded. For "jpeg" the size is in the file.

        Never waits. While the last picture is on its way this one is kept, in place of one kept
        before.
        """
        data = memoryview(picture).cast("B")
        width = self.width if width is None else width
        height = self.height if height is None else height
        if format == "jpeg":
            width = height = stride = 0
        else:
            row = width * 4
            if width < 1 or height < 1:
                raise ValueError(f"a picture can't be {width}x{height} pixels")
            if stride and stride < row:
                raise ValueError(f"a stride of {stride} bytes is less than a row of {row}")
            least = (stride or row) * (height - 1) + row
            if not least <= len(data) <= (stride or row) * height:
                raise ValueError(f"{width}x{height} pixels take {least} bytes, not {len(data)}")
            if row * height > self._max_frame:
                raise ValueError(f"{width}x{height} is more than the {self._max_frame} bytes allowed")
        if len(data) > self._max_frame:
            raise ValueError(f"{len(data)} bytes are more than the {self._max_frame} allowed")
        header = struct.pack(">B3xIII", _FORMATS[format], width, height, stride)
        with self._changed:
            if not self._ready:
                # The script may draw over its own buffer before this is sent.
                self._latest = (header, bytes(data))
                return
            self._ready = False
        self._pipe.write(_FRAME, header, data)

    def show_array(self, array):
        """Shows a numpy array: height x width, or that x 3 or 4 channels; uint8, or 0.0 to 1.0."""
        import numpy

        array = numpy.asarray(array)
        if array.dtype.kind == "f":
            array = (numpy.clip(array, 0, 1) * 255 + 0.5).astype(numpy.uint8)
        elif array.dtype != numpy.uint8:
            raise ValueError(f"an array of {array.dtype} isn't a picture; use uint8 or floats")
        if array.ndim == 2:
            array = numpy.repeat(array[:, :, None], 3, axis=2)
        if array.ndim != 3 or array.shape[2] not in (3, 4):
            raise ValueError(f"an array of shape {array.shape} isn't a picture")
        height, width, channels = array.shape
        if channels == 3:
            opaque = numpy.full((height, width, 4), 255, numpy.uint8)
            opaque[:, :, :3] = array
            array = opaque
        self.show(numpy.ascontiguousarray(array), width, height)

    def show_figure(self, figure):
        """Shows a matplotlib figure, drawn at the surface's size and scale."""
        from matplotlib.backends.backend_agg import FigureCanvasAgg

        canvas = FigureCanvasAgg(figure)
        figure.set_dpi(96 * self.scale)
        # Matplotlib rounds down: without the half a pixel the picture can be one too small.
        figure.set_size_inches((self.width + 0.5) / figure.dpi, (self.height + 0.5) / figure.dpi)
        canvas.draw()
        width, height = canvas.get_width_height()
        self.show(canvas.buffer_rgba(), width, height)

    def describe(self, state=None, label=None):
        """Says in words what is shown now, for screen readers and agents."""
        texts = {"state": state, "label": label}
        texts = {name: str(text) for name, text in texts.items() if text is not None}
        if not texts or not texts.get("label", "label").strip():
            raise ValueError("a description needs a state or a label, and a label some text")
        self._write_json(_DESCRIBE, texts, _MAX_TEXT)

    def send(self, data):
        """Sends the app a message: anything `json` can write."""
        self._write_json(_MESSAGE, data, self._max_message)

    def error(self, text):
        """Tells the app that something went wrong. The program goes on."""
        self._pipe.write(_ERROR, _cut(str(text)))

    # Not for the script.

    def _write_json(self, kind, value, limit):
        data = json.dumps(value, allow_nan=False).encode()
        if len(data) > limit:
            raise ValueError(f"{len(data)} bytes are more than the {limit} allowed")
        self._pipe.write(kind, data)

    def _draw_in(self, fps, next_draw):
        """Seconds until a draw, or None while there is nothing to draw on or for."""
        if not (self._ready and self.visible and self.width and self.height):
            return None
        if fps:
            return max(0.0, next_draw - time.monotonic())
        return 0.0 if self._dirty else None

    def _apply(self, event):
        kind = event["type"]
        if kind == "resize":
            self.width, self.height = event["pixel_width"], event["pixel_height"]
            self.scale = event["scale"]
        elif kind == "visible":
            self.visible = event["on"]
        elif kind == "theme":
            self.theme = event["theme"]
        elif kind == "focus":
            self.focused = event["on"]
        elif kind in ("pointer", "wheel"):
            event["x"] *= self.scale
            event["y"] *= self.scale
        if kind in ("resize", "visible", "theme"):
            self._dirty = True
        return event

    def _read(self):
        while True:
            packet = self._pipe.read()
            if packet is None or packet[0] == _TO_CLOSE:
                break
            kind, payload = packet
            frame = None
            with self._changed:
                if kind == _TO_EVENT:
                    self._incoming.append(json.loads(payload))
                elif kind == _TO_MESSAGE:
                    self._incoming.append({"type": "message", "data": json.loads(payload)})
                elif kind == _TO_SYNC:
                    self._batch = (struct.unpack(">I", payload)[0], self._incoming)
                    self._incoming = []
                elif kind == _TO_READY:
                    frame, self._latest = self._latest, None
                    self._ready = frame is None
                self._changed.notify_all()
            if frame is not None:
                self._pipe.write(_FRAME, *frame)
        with self._changed:
            self._closed = True
            self._changed.notify_all()
        # The window is gone. A script that doesn't notice must not go on without it.
        time.sleep(_TIME_TO_FINISH)
        os._exit(self._status)

    def _finish(self, status):
        """Sends the picture still waiting and says goodbye, so that hob sees how this ended."""
        self._status = status or 0
        deadline = time.monotonic() + _TIME_TO_FINISH
        with self._changed:
            self._changed.wait_for(
                lambda: self._closed or self._latest is None, deadline - time.monotonic()
            )
            if self._closed:
                return
        self._pipe.write(_BYE)
        with self._changed:
            self._changed.wait_for(lambda: self._closed, deadline - time.monotonic())


def connect(label, state=""):
    """Tells hob that the program is ready, and returns the `Surface`.

    `label` names the surface for screen readers and agents, and `state` says in words what it
    shows; keep that up to date with `Surface.describe`.
    """
    global _surface
    if _pipe is None:
        raise RuntimeError("this script is run by hob: python hob_surface.py script.py")
    if _surface is not None:
        raise RuntimeError("already connected")
    hello = {"versions": [VERSION], "label": label, "state": state}
    _pipe.write(_HELLO, json.dumps(hello).encode())
    answer = _pipe.read()
    if answer is None or answer[0] != _TO_HELLO:
        sys.exit(0)  # The window has closed, or doesn't speak this version, which it logs.
    _surface = Surface(_pipe, json.loads(answer[1]))
    return _surface


def _cut(text):
    return text.encode("utf-8", "replace")[: _MAX_TEXT - 4].decode("utf-8", "ignore").encode()


def _take_over_stdio(send_stderr):
    """Keeps the pipes to hob, and gives the script others in their place."""
    global _pipe
    source, target = os.dup(0), os.dup(1)
    if os.name == "nt":
        # In text mode Windows writes \n as \r\n and stops reading at a byte 26. Python has set the
        # standard streams to binary already; this is so that nothing depends on it.
        import msvcrt

        msvcrt.setmode(source, os.O_BINARY)
        msvcrt.setmode(target, os.O_BINARY)
    _pipe = _Pipe(source, target)

    nothing = os.open(os.devnull, os.O_RDWR)
    os.dup2(nothing, 0)
    if not send_stderr:
        os.dup2(2, 1)
        return lambda: None

    # An app without a console has no standard error on Windows. This sends it as packets.
    reader, writer = os.pipe()
    os.dup2(writer, 1)
    os.dup2(writer, 2)
    os.close(writer)
    if sys.stderr is None or sys.stdout is None:
        sys.stdout = open(1, "w", encoding="utf-8", errors="replace", buffering=1, closefd=False)
        sys.stderr = open(2, "w", encoding="utf-8", errors="replace", buffering=1, closefd=False)

    def send():
        while True:
            text = os.read(reader, 32 * 1024)
            if not text:
                return
            _pipe.write(_LOG, text)

    thread = threading.Thread(target=send, name="hob_surface_log", daemon=True)
    thread.start()

    def finish():
        os.dup2(nothing, 1)
        os.dup2(nothing, 2)
        thread.join(_TIME_TO_FINISH)

    return finish


def _main():
    import runpy
    import traceback

    arguments = sys.argv[1:]
    send_stderr = arguments[:1] == ["--send-stderr"]
    if send_stderr:
        arguments = arguments[1:]
    if not arguments:
        sys.exit("usage: python hob_surface.py [--send-stderr] script.py [arguments]")
    finish_log = _take_over_stdio(send_stderr)

    # The script's `import hob_surface` finds this module, not a second copy of it.
    sys.modules["hob_surface"] = sys.modules["__main__"]
    sys.argv = arguments
    sys.path[0] = os.path.dirname(os.path.abspath(arguments[0]))
    status = 0
    try:
        runpy.run_path(arguments[0], run_name="__main__")
    except SystemExit as exit:
        status = exit.code
        if status is not None and not isinstance(status, int):
            print(status, file=sys.stderr)
            status = 1
    except BaseException as error:
        # Without the lines about this file and runpy.
        traceback.print_exception(type(error), error, _script_traceback(error, arguments[0]))
        status = 1
    for stream in (sys.stdout, sys.stderr):
        stream.flush()
    finish_log()
    if _surface is not None:
        _surface._finish(status)
    sys.exit(status)


def _script_traceback(error, script):
    trace = error.__traceback__
    while trace is not None and trace.tb_frame.f_code.co_filename != script:
        trace = trace.tb_next
    return trace or error.__traceback__


if __name__ == "__main__":
    _main()
