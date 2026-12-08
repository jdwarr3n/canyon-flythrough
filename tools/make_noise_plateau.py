"""Make a starting surface with nothing of the real canyon in it: random noise on a
plain that tilts slightly down to the west.

The result, dems/noise_plateau/noise_plateau.bin, has the same layout as the files convert_dem.py
makes, and the same size as the real map. It is:

  1. A plain that falls steadily from HIGH_METRES on the east edge to LOW_METRES on
     the west edge. Nothing else tells the water where to go.
  2. Random noise at several scales added together, from hills NOISE_SAMPLES across
     down to a few samples, each scale half the height of the one before.

Nothing else is done to it: hollows in the noise are left as they are, and no course
is marked for the river. The simulation starts dry, and the water finds its own way.

Run from the repository folder:  python tools/make_noise_plateau.py
"""

from pathlib import Path
import struct

import numpy as np
from scipy import ndimage

DEM = Path(__file__).resolve().parent.parent / "dems" / "noise_plateau"

COLS, ROWS = 3000, 2000
HIGH_METRES = 2000.0       # the plain's height on the east edge
LOW_METRES = 1750.0        # and on the west edge
NOISE_METRES = 30.0        # the most the noise raises or lowers the plain
NOISE_SAMPLES = 80.0       # the smoothing of the broadest noise, in samples; halved for each finer scale
NOISE_SCALES = 6
SEED = 665

# The tilted plain.
tilt = np.linspace(LOW_METRES, HIGH_METRES, COLS)[np.newaxis, :].repeat(ROWS, axis=0)

# The noise: smoothed white noise at each scale, each brought to the same spread
# before it is weighted, then the sum scaled so its largest value is NOISE_METRES.
rng = np.random.default_rng(SEED)
noise = np.zeros((ROWS, COLS))
for scale in range(NOISE_SCALES):
    layer = ndimage.gaussian_filter(rng.standard_normal((ROWS, COLS)), NOISE_SAMPLES / 2 ** scale, mode="reflect")
    noise += layer / layer.std() / 2 ** scale
noise *= NOISE_METRES / np.abs(noise).max()

heights = np.round((tilt + noise) * 10.0).astype("<u2")
with open(DEM / "noise_plateau.bin", "wb") as f:
    f.write(struct.pack("<II", COLS, ROWS))
    f.write(heights.tobytes())
print(f"noise_plateau.bin: {COLS} wide x {ROWS} tall, heights {heights.min()} to {heights.max()} dm")
