"""A moving test picture: colour bars that slide, and a white cross under the pointer."""

import hob_surface

BARS = [(255, 255, 255), (255, 255, 0), (0, 255, 255), (0, 255, 0), (255, 0, 255), (255, 0, 0), (0, 0, 255)]


def draw(width, height, shift, pointer):
    bar = width // len(BARS) + 1
    row = b"".join(bytes((*colour, 255)) * bar for colour in BARS)
    start = shift % (len(row) // 4) * 4
    picture = bytearray((row + row)[start : start + width * 4] * height)
    if pointer:
        x, y = (min(max(int(at), 0), size - 1) for at, size in zip(pointer, (width, height)))
        picture[y * width * 4 : (y + 1) * width * 4] = b"\xff" * (width * 4)
        for line in range(height):
            at = (line * width + x) * 4
            picture[at : at + 4] = b"\xff\xff\xff\xff"
    return picture


surface = hob_surface.connect(label="Test picture", state="Colour bars moving to the left")
shift, pointer = 0, None
for event in surface.events(fps=60):
    if event["type"] == "draw":
        shift += 4
        surface.show(draw(surface.width, surface.height, shift, pointer))
    elif event["type"] == "pointer":
        pointer = None if event["phase"] == "leave" else (event["x"], event["y"])
