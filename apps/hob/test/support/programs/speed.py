"""Shows frames as fast as asked: speed.py FPS, or 0 for as fast as they are taken."""

import sys

import hob_surface

fps = float(sys.argv[1]) or 100_000
surface = hob_surface.connect(label="Speed")
pictures = []
number = 0
for event in surface.events(fps=fps):
    if event["type"] == "resize":
        size = surface.width * surface.height
        pictures = [bytes([shade, shade, shade, 255]) * size for shade in range(0, 256, 32)]
    elif event["type"] == "draw":
        number += 1
        surface.show(pictures[number % len(pictures)])
