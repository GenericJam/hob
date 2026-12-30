"""A live plot with matplotlib. The app sends numbers; the last 200 are drawn.

    Hob.Surface.Program.send_message(plot, 42.5)
"""

from collections import deque

import matplotlib
import matplotlib.pyplot as plt

import hob_surface

matplotlib.use("agg")
values = deque(maxlen=200)
surface = hob_surface.connect(label="Live plot", state="No values yet")

for event in surface.events():
    if event["type"] == "message":
        values.append(event["data"])
        surface.describe(f"{len(values)} values, the last {values[-1]}, the highest {max(values)}")
        surface.redraw()
    elif event["type"] == "draw":
        with plt.style.context("dark_background" if surface.theme == "dark" else "default"):
            figure, axes = plt.subplots()
            axes.plot(values)
            surface.show_figure(figure)
            plt.close(figure)
