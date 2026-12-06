"""Make the plateau the erosion starts from: the Grand Canyon filled back in.

The result, dem/gc_plateau.bin, has the same layout as the files convert_dem.py
makes. It is an invented starting surface, not a reconstruction of the real one:

  1. A flat plateau that slopes gently down from where the river enters (the
     south-east corner) to where it leaves (the west edge).
  2. A faint print of the real canyon pressed into it, at most GHOST_METRES deep,
     so the river and its side streams start out along their real courses.
  3. Low, smooth bumps, so rain gathers into streams instead of running in a sheet.
  4. Every hollow filled level, so all the water can reach the way out.
  5. A notch at the way out, cut down to the height of the real river there.

It also writes dem/gc_river.bin: the course of the river across the plateau, from
where the simulation pours it in to the notch. The simulation starts with water lying
along it, so the river does not have to cross a dry plateau first. The layout is:
    number of samples  (4 bytes, unsigned, little-endian)
    then for each sample its column and row  (2 bytes each, unsigned, little-endian)

Run from the repository folder:  python tools/make_plateau.py
"""

from pathlib import Path
import struct

import numpy as np
from scipy import ndimage
from skimage.graph import route_through_array
from skimage.morphology import reconstruction

DEM = Path(__file__).resolve().parent.parent / "dem"

RIVER_IN = (2880, 1999)    # column and row where the real river enters the map
RIVER_OUT = (0, 1721)      # and where it leaves
RIVER_SOURCE = (2829, 1950)   # where the simulation pours the river in: RIVER_SOURCE in main.gd
HIGH_METRES = 2000.0       # plateau height where the river enters
LOW_METRES = 1750.0        # and where it leaves
GHOST_METRES = 160.0       # the depth of the print of the real canyon
BUMP_METRES = 12.0         # the height of the bumps
NOTCH_ROWS = 4             # the notch is this many rows either side of RIVER_OUT

with open(DEM / "gc_dem.bin", "rb") as f:
    cols, rows = struct.unpack("<II", f.read(8))
    real = np.frombuffer(f.read(), dtype="<u2").reshape(rows, cols) / 10.0   # metres

# How deep the real canyon is everywhere: the gap between the real ground and a
# surface stretched across the rims. The rim surface is worked out on a coarse grid:
# the highest ground within 12 km, then the lowest of that within 12 km, smoothed.
coarse = real.reshape(rows // 10, 10, cols // 10, 10).max(axis=(1, 3))
rim = ndimage.minimum_filter(ndimage.maximum_filter(coarse, 81, mode="nearest"), 81, mode="nearest")
rim = ndimage.zoom(ndimage.gaussian_filter(rim, 8, mode="nearest"), 10, order=1)
canyon_depth = ndimage.gaussian_filter(np.clip(rim - real, 0.0, None), 2)
ghost = GHOST_METRES * np.clip(canyon_depth / 1300.0, 0.0, 1.0)

# The sloping plateau: height falls steadily along the line from RIVER_IN to RIVER_OUT.
x, y = np.meshgrid(np.arange(cols, dtype=np.float64), np.arange(rows, dtype=np.float64))
along = np.array(RIVER_OUT, dtype=np.float64) - np.array(RIVER_IN, dtype=np.float64)
travelled = ((x - RIVER_IN[0]) * along[0] + (y - RIVER_IN[1]) * along[1]) / (along @ along)
slope = HIGH_METRES + (LOW_METRES - HIGH_METRES) * travelled

# Smooth bumps about 3 km across.
bumps = ndimage.gaussian_filter(np.random.default_rng(665).standard_normal((rows, cols)), 40)
bumps *= BUMP_METRES / np.abs(bumps).max()

plateau = slope - ghost + bumps

# Fill every hollow up to the level where it spills, so water anywhere on the map
# has a way down to RIVER_OUT. The edges of the map are walls, except at the notch.
seed = np.full_like(plateau, plateau.max())
seed[RIVER_OUT[1], RIVER_OUT[0]] = plateau[RIVER_OUT[1], RIVER_OUT[0]]
filled = reconstruction(seed, plateau, method="erosion")
raised = filled - plateau
print(f"hollows filled: {np.count_nonzero(raised > 1.0)} samples raised over 1 m, "
      f"the most by {raised.max():.0f} m")

# The notch: where the river leaves, the edge is cut down to the real river.
notch = slice(RIVER_OUT[1] - NOTCH_ROWS, RIVER_OUT[1] + NOTCH_ROWS + 1)
filled[notch, 0] = real[RIVER_OUT[1], RIVER_OUT[0]]

heights = np.round(filled * 10.0).astype("<u2")
with open(DEM / "gc_plateau.bin", "wb") as f:
    f.write(struct.pack("<II", cols, rows))
    f.write(heights.tobytes())
print(f"gc_plateau.bin: {cols} wide x {rows} tall, heights {heights.min()} to {heights.max()} dm, "
      f"notch at {real[RIVER_OUT[1], RIVER_OUT[0]]:.0f} m")

# The course of the river: the route from the source to the way out that keeps to the
# lowest ground of the real canyon. The print of the canyon in the plateau follows it.
course, _ = route_through_array((real - real.min() + 1.0) ** 2,
    (RIVER_SOURCE[1], RIVER_SOURCE[0]), (RIVER_OUT[1], RIVER_OUT[0]), fully_connected=True)
with open(DEM / "gc_river.bin", "wb") as f:
    f.write(struct.pack("<I", len(course)))
    for row, col in course:
        f.write(struct.pack("<HH", col, row))
print(f"gc_river.bin: the river's course, {len(course)} samples")
