"""Shows one numpy array after another. For the tests."""

import numpy

import hob_surface

pictures = [
    numpy.array([[0, 9]], dtype=numpy.uint8),
    numpy.array([[[1, 2, 3]], [[4, 5, 6]]], dtype=numpy.uint8),
    numpy.array([[[1.5, 0.5, 0.0, -1.0]]]),
    numpy.full((4, 4, 4), 7, numpy.uint8)[::2, ::2],
]

surface = hob_surface.connect(label="Arrays")
for picture in pictures:
    # Waits until the last one has been sent, so that none is replaced.
    with surface._changed:
        surface._changed.wait_for(lambda: surface._ready)
    surface.show_array(picture)
