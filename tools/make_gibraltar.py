"""Make a starting surface that looks like the Strait of Gibraltar before the
Zanclean flood: the Atlantic on the west, a dry Mediterranean basin on the east, and
a land bridge between them.

It is an estimate drawn by formula, not a reconstruction and not real elevation data.
The map is the size of the others, 3000 x 2000 samples of 30 m: 90 km west to east,
60 km north to south. The pieces, with heights in metres above today's sea level:

  1. A corridor running west to east between two landmasses, Spain to the north and
     Morocco to the south. It is NARROWS_KM wide at its narrowest and opens out to
     MOUTH_KM at both ends, and it trends slightly north of east, as the real one does.
  2. Along the corridor's axis the floor rises from ATLANTIC_METRES at the west edge
     to the sill, SILL_METRES, and then falls to ALBORAN_METRES at the east edge. The
     sill is the land bridge: the lowest way across, at about today's sea level. The
     gorge that the flood cut through it (today 300 to 900 m deep) is not there.
  3. Across the corridor the floor is a smooth trough, rising to SHORE_METRES at the
     foot of the land on each side.
  4. The land rises from there toward LAND_METRES, with hills of noise on it.
  5. Fine noise everywhere, FLOOR_NOISE_METRES high on the corridor floor.

The file, dems/gibraltar/gibraltar.bin, has the layout convert_dem.py makes. Its heights cannot
be negative, so they are stored above a datum DATUM_METRES below today's sea level:
a stored height of DATUM_METRES is sea level.

Run from the repository folder:  python tools/make_gibraltar.py
With a file name as well, it also saves a picture of the map there:
    python tools/make_gibraltar.py picture.png
"""

from pathlib import Path
import struct
import sys

import numpy as np
from scipy import ndimage

DEM = Path(__file__).resolve().parent.parent / "dems" / "gibraltar"

COLS, ROWS = 3000, 2000
KM = 1000.0 / 30.0             # samples in a kilometre
DATUM_METRES = 2000.0          # stored height = height above sea level + this

SILL_KM = 40.0                 # how far east of the west edge the sill is
NARROWS_KM = 14.0              # the corridor's width at its narrowest (Tarifa to Punta Cires today)
NARROWS_AT_KM = 62.0           # how far east of the west edge that is
MOUTH_KM = 44.0                # the corridor's width at the west and east edges
TREND_KM = 8.0                 # how much farther north the corridor is at the east edge than the west

ATLANTIC_METRES = -700.0       # the corridor floor at the west edge
SILL_METRES = 0.0              # the lowest point of the land bridge
ALBORAN_METRES = -1400.0       # the floor of the dry basin at the east edge
SHORE_METRES = 30.0            # the foot of the land, either side of the corridor
LAND_METRES = 700.0            # what the land rises toward, far from the corridor
LAND_RISE_KM = 9.0             # the distance over which it does most of its rising
HILL_METRES = 150.0            # the height of the hills on the highest land
FLOOR_NOISE_METRES = 8.0       # the noise on the corridor floor and the shore
SEED = 665


def noise(rng, broadest, scales):
    """Smoothed white noise at several scales added together, scaled to -1..1."""
    total = np.zeros((ROWS, COLS))
    for scale in range(scales):
        layer = ndimage.gaussian_filter(rng.standard_normal((ROWS, COLS)), broadest / 2 ** scale, mode="reflect")
        total += layer / layer.std() / 2 ** scale
    return total / np.abs(total).max()


x_km = np.arange(COLS) / KM
y_km = np.arange(ROWS) / KM
length_km = x_km[-1]

# The corridor: where its axis is, and how wide it is, at each column.
axis_km = y_km[-1] / 2 + TREND_KM * (0.5 - x_km / length_km)   # north is row 0
toward_mouth = np.where(x_km < NARROWS_AT_KM,
    (NARROWS_AT_KM - x_km) / NARROWS_AT_KM, (x_km - NARROWS_AT_KM) / (length_km - NARROWS_AT_KM))
half_width_km = (NARROWS_KM + (MOUTH_KM - NARROWS_KM) * toward_mouth ** 1.5) / 2

# The floor along the axis: up from the Atlantic to the sill, down into the Alboran.
west_of_sill = np.clip(1 - x_km / SILL_KM, 0, 1)
east_of_sill = np.clip((x_km - SILL_KM) / (length_km - SILL_KM), 0, 1)
floor = SILL_METRES + (ATLANTIC_METRES - SILL_METRES) * west_of_sill ** 1.3 \
    + (ALBORAN_METRES - SILL_METRES) * east_of_sill ** 1.2
floor = ndimage.gaussian_filter1d(floor, 2 * KM, mode="nearest")   # round the crest of the sill

# Each sample's place across the corridor: 0 on the axis, 1 at the foot of the land.
from_axis_km = np.abs(y_km[:, np.newaxis] - axis_km[np.newaxis, :])
across = from_axis_km / half_width_km[np.newaxis, :]
inland_km = np.clip(from_axis_km - half_width_km[np.newaxis, :], 0, None)

trough = floor[np.newaxis, :] + (SHORE_METRES - floor[np.newaxis, :]) * np.clip(across, 0, 1) ** 2
risen = 1 - np.exp(-inland_km / LAND_RISE_KM)
rng = np.random.default_rng(SEED)
hills = noise(rng, 60.0, 5)
fine = noise(rng, 40.0, 6)
metres = trough + (LAND_METRES - SHORE_METRES) * risen + HILL_METRES * risen * hills + FLOOR_NOISE_METRES * fine

heights = np.round((metres + DATUM_METRES) * 10.0).astype("<u2")
with open(DEM / "gibraltar.bin", "wb") as f:
    f.write(struct.pack("<II", COLS, ROWS))
    f.write(heights.tobytes())
print(f"gibraltar.bin: {COLS} wide x {ROWS} tall, {metres.min():.0f} to {metres.max():.0f} m above sea level, "
      f"stored {heights.min()} to {heights.max()} dm")

if len(sys.argv) > 1:
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    from matplotlib.colors import LightSource, TwoSlopeNorm

    small = metres[::4, ::4]
    extent = (0, length_km, y_km[-1], 0)
    norm = TwoSlopeNorm(vmin=metres.min(), vcenter=0.0, vmax=metres.max())
    colours = np.vstack([plt.cm.Blues_r(np.linspace(0.0, 0.85, 128)), plt.cm.YlOrBr(np.linspace(0.15, 0.9, 128))])
    cmap = matplotlib.colors.ListedColormap(colours)
    shaded = LightSource(azdeg=315, altdeg=45).shade(small, cmap=cmap, norm=norm, vert_exag=4, dx=120, dy=120,
        blend_mode="soft")
    figure, axes = plt.subplots(figsize=(15, 9.5))
    axes.imshow(shaded, extent=extent)
    axes.contour(small, levels=[0.0], colors="black", linewidths=1.0, extent=(0, length_km, 0, y_km[-1]))
    lines = axes.contour(small, levels=[-1200, -900, -600, -300, 300, 600], colors="black", linewidths=0.3,
        linestyles="solid", extent=(0, length_km, 0, y_km[-1]))
    axes.clabel(lines, fmt="%d", fontsize=7)
    axes.set_xlabel("km east of the west edge")
    axes.set_ylabel("km south of the north edge")
    axes.set_title("Estimated ground before the flood. Metres above today's sea level; heavy line is 0 m")
    figure.colorbar(plt.cm.ScalarMappable(norm=norm, cmap=cmap), ax=axes, shrink=0.8, label="metres")
    figure.savefig(sys.argv[1], dpi=110, bbox_inches="tight")
    print("picture saved:", sys.argv[1])
