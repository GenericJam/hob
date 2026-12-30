"""Never looks at its events. For the tests."""

import time

import hob_surface

hob_surface.connect(label="Stubborn")
while True:
    time.sleep(0.1)
