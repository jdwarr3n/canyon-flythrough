"""Make a starting surface for flooding the whole Mediterranean: today's sea floor
and land, with the Strait of Gibraltar closed by a land bridge.

The heights are real: NOAA's ETOPO1, one value every arc-minute. They are today's
ground, not the ground of five million years ago. The sediment and salt laid down
since are still there, and the gorge the flood cut is filled by the land bridge and
nowhere else undone. Only two things are changed:

  1. Gibraltar is closed, but for a notch. A ridge runs north to south across the
     strait at SILL_LONGITUDE. Its crest is SILL_METRES, above sea level, and it
     falls away east and west by SILL_FALL_PER_KM until it meets the sea floor.
     Where the strait is deepest today the crest is lower, NOTCH_METRES, over a
     width of NOTCH_SAMPLES: the notch the Atlantic first runs through.
  2. The Dardanelles are closed, by raising a small patch of them to
     WALL_METRES. That leaves the Black Sea out of the flood.

The map covers WEST to EAST and SOUTH to NORTH degrees, COLS samples wide. A sample
is the same distance on the ground east-west and north-south at MIDDLE_LATITUDE:
about 1.4 km.

The file, dems/mediterranean/mediterranean.bin, starts like the files convert_dem.py makes: the
number of columns and of rows (4 bytes each, unsigned, little-endian), then the
heights, row by row from the north edge (2 bytes each, unsigned, little-endian). But
the heights are NOT decimetres. The range here, from the sea floor to the Alps, is
too great for that. A stored value is
    (metres above sea level + DATUM_METRES) x STEPS_PER_METRE
so heights are in steps of 20 cm above a datum 6,000 m below sea level.

It also writes dems/mediterranean/mediterranean_layers.bin: rock layers for this map, in the layout
of gc_layers.bin (see fit_layers.py). They are level, LAYER_METRES thick, and one of
the boundaries between them is sea level.

It also writes the Atlantic, which is where the flood comes from:

  - dems/mediterranean/atlantic_source.txt: a line of held samples (see held_file in
    main.gd) running north to south across the approach to the strait, SOURCE_KM west
    of the crest of the land bridge. Each is held full to sea level and sends water
    east. Together they send SOURCE_FLOW, shared out by depth. That is the most the
    flood can carry; while the notch takes less, the rest flows back into the line
    and is gone.
  - dems/mediterranean/atlantic_water.raw: the water at the start, with the Atlantic
    full to sea level and the Mediterranean dry. It is not compressed. To turn it
    into the atlantic_water.bin that the example loads, name the .raw file as the
    example's water_file and run, from the repository folder:
        godot --path . -- --shot --example=mediterranean_flood --save-water=res://dems/mediterranean/atlantic_water.bin
    Then name the .bin file as the water_file again and delete the .raw file.

The ETOPO1 data is downloaded on the first run and kept in dems/mediterranean/etopo/.

Run from the repository folder:  python tools/make_mediterranean.py
With a file name as well, it also saves a picture of the map there:
    python tools/make_mediterranean.py picture.png
"""

from pathlib import Path
import struct
import sys
import urllib.request

import numpy as np
from scipy import ndimage
from scipy.io import netcdf_file

DEM = Path(__file__).resolve().parent.parent / "dems" / "mediterranean"
SOURCE = DEM / "etopo" / "etopo1_mediterranean.nc"
SOURCE_URL = ("https://coastwatch.pfeg.noaa.gov/erddap/griddap/etopo180.nc"
    "?altitude[(29.5):1:(46.5)][(-10.5):1:(37.5)]")

WEST, EAST = -10.0, 37.0       # degrees of longitude
SOUTH, NORTH = 30.0, 46.0      # degrees of latitude
MIDDLE_LATITUDE = 38.0
COLS = 3000
DATUM_METRES = 6000.0
STEPS_PER_METRE = 5.0

SILL_LONGITUDE = -5.75         # the Camarinal Sill, the shallowest part of the strait today
SILL_LATITUDES = (35.5, 36.5)  # the ridge is built only between these
SILL_METRES = 20.0             # the crest of the land bridge
NOTCH_METRES = -30.0           # the crest in the notch
NOTCH_SAMPLES = 3              # the width of the notch, north to south
SILL_FALL_PER_KM = 20.0        # how fast the ridge falls away east and west of the crest
WALL_BOX = (26.1, 26.8, 40.0, 40.5)   # the Dardanelles: west, east, south, north
WALL_METRES = 50.0
LAYER_METRES = 2000.0          # the thickness of each rock layer
SOURCE_KM = 22.0               # how far west of the crest the line of source samples is
SOURCE_FLOW = 340e6            # what the line sends east in all, in cubic metres a second

if not SOURCE.exists():
    SOURCE.parent.mkdir(exist_ok=True)
    print("downloading ETOPO1 ...")
    urllib.request.urlretrieve(SOURCE_URL, SOURCE)

with netcdf_file(SOURCE, "r", mmap=False) as data:
    source_lat = data.variables["latitude"][:].astype(np.float64)
    source_lon = data.variables["longitude"][:].astype(np.float64)
    source = data.variables["altitude"][:].astype(np.float64)

# The map's samples: evenly spaced in longitude, and in latitude by the same distance
# on the ground at the middle latitude.
degrees_per_col = (EAST - WEST) / COLS
degrees_per_row = degrees_per_col * np.cos(np.radians(MIDDLE_LATITUDE))
ROWS = int(round((NORTH - SOUTH) / degrees_per_row))
lon = WEST + (np.arange(COLS) + 0.5) * degrees_per_col
lat = NORTH - (np.arange(ROWS) + 0.5) * degrees_per_row       # row 0 is the north edge
sample_km = degrees_per_row * 111.2

at_lat = (lat - source_lat[0]) / (source_lat[1] - source_lat[0])
at_lon = (lon - source_lon[0]) / (source_lon[1] - source_lon[0])
metres = ndimage.map_coordinates(source, np.meshgrid(at_lat, at_lon, indexing="ij"), order=1)

# Close Gibraltar: nothing in the strait is left lower than the ridge.
km_from_crest = np.abs(lon - SILL_LONGITUDE) * 111.2 * np.cos(np.radians(36.0))
in_strait = (lat >= SILL_LATITUDES[0]) & (lat <= SILL_LATITUDES[1])
before = metres.copy()
# The notch is at the latitude where the strait is deepest today, on the crest line.
crest_col = int(np.argmin(km_from_crest))
strait_rows = np.flatnonzero(in_strait)
notch_row = int(strait_rows[np.argmin(metres[strait_rows, crest_col])])
crest = np.full(ROWS, SILL_METRES)
crest[notch_row - NOTCH_SAMPLES // 2: notch_row + NOTCH_SAMPLES // 2 + 1] = NOTCH_METRES
ridge = crest[:, np.newaxis] - SILL_FALL_PER_KM * km_from_crest[np.newaxis, :]
metres[in_strait, :] = np.maximum(metres[in_strait, :], ridge[in_strait, :])
print(f"the notch: column {crest_col}, row {notch_row}")
print(f"land bridge: {np.count_nonzero(metres != before)} samples raised, the most by "
      f"{(metres - before).max():.0f} m")

# Close the Dardanelles.
wall = np.ix_((lat >= WALL_BOX[2]) & (lat <= WALL_BOX[3]), (lon >= WALL_BOX[0]) & (lon <= WALL_BOX[1]))
metres[wall] = np.maximum(metres[wall], WALL_METRES)

heights = np.round((metres + DATUM_METRES) * STEPS_PER_METRE).astype("<u2")
with open(DEM / "mediterranean.bin", "wb") as f:
    f.write(struct.pack("<II", COLS, ROWS))
    f.write(heights.tobytes())
print(f"mediterranean.bin: {COLS} wide x {ROWS} tall, a sample is {sample_km:.2f} km, "
      f"{metres.min():.0f} to {metres.max():.0f} m above sea level")

# The rock layers: six surfaces, the top of the rock and then the bottoms of layers A
# to E, each the same everywhere. Six layers have five boundaries; the middle one is
# sea level. The grid is as small as the layout allows, 2 x 2.
surfaces = [metres.max() + LAYER_METRES] + [LAYER_METRES * n for n in (2, 1, 0, -1, -2)]
with open(DEM / "mediterranean_layers.bin", "wb") as f:
    f.write(struct.pack("<III", 2, 2, len(surfaces)))
    for surface in surfaces:
        f.write(np.full((2, 2), surface, dtype="<f4").tobytes())
print("mediterranean_layers.bin: boundaries at", ", ".join(f"{s:.0f}" for s in surfaces[1:]), "m")

# The Atlantic at the start: every sample below sea level that the sea reaches from
# the west edge without crossing the crest of the land bridge, full to sea level.
west_of_crest = np.ones((ROWS, COLS), dtype=bool)
west_of_crest[np.ix_(in_strait, np.arange(COLS) >= crest_col)] = False
seas, _ = ndimage.label((metres < 0.0) & west_of_crest)
atlantic = np.isin(seas, np.unique(seas[:, 0][seas[:, 0] > 0]))
water = np.where(atlantic, -metres, 0.0).astype("<f4")
with open(DEM / "atlantic_water.raw", "wb") as f:
    f.write(struct.pack("<II", COLS, ROWS))
    f.write(water.tobytes())
print(f"atlantic_water.raw: {water.sum() * (sample_km * 1000) ** 2 / 1e9:.0f} cubic km of water")

# The line of source samples: the Atlantic's samples in one column, through the strait.
source_col = crest_col - int(round(SOURCE_KM / sample_km))
source_rows = [row for row in strait_rows if atlantic[row, source_col]]
depths = np.array([-metres[row, source_col] for row in source_rows])
with open(DEM / "atlantic_source.txt", "w") as f:
    print("# The source of the flood: a line of held samples across the approach to the", file=f)
    print("# Strait of Gibraltar, made by tools/make_mediterranean.py. Each is held full to sea", file=f)
    print(f"# level and sends water east; together they send {SOURCE_FLOW:.0f} cubic metres a second.", file=f)
    print("# Each line: column, row, depth of water held there (m), then the fixed flow out of", file=f)
    print("# the sample to the west, east, north and south (cubic metres a second).", file=f)
    for row, depth in zip(source_rows, depths):
        print(f"{source_col} {row} {depth:.1f} 0 {SOURCE_FLOW * depth / depths.sum():.0f} 0 0", file=f)
print(f"atlantic_source.txt: {len(source_rows)} samples in column {source_col}, rows {source_rows[0]} to "
      f"{source_rows[-1]}, {depths.min():.0f} to {depths.max():.0f} m deep")

if len(sys.argv) > 1:
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    from matplotlib.colors import LightSource, TwoSlopeNorm

    norm = TwoSlopeNorm(vmin=-5200.0, vcenter=0.0, vmax=4000.0)
    colours = np.vstack([plt.cm.Blues_r(np.linspace(0.0, 0.85, 128)), plt.cm.YlOrBr(np.linspace(0.15, 0.9, 128))])
    cmap = matplotlib.colors.ListedColormap(colours)
    light = LightSource(azdeg=315, altdeg=45)

    def draw(axes, rows, cols, exaggeration):
        part = metres[rows, cols]
        extent = (lon[cols][0], lon[cols][-1], lat[rows][-1], lat[rows][0])
        axes.imshow(light.shade(part, cmap=cmap, norm=norm, vert_exag=exaggeration,
            dx=sample_km * 1000, dy=sample_km * 1000, blend_mode="soft"), extent=extent, aspect="auto")
        axes.contour(lon[cols], lat[rows], part, levels=[0.0], colors="black", linewidths=0.6)
        return part

    figure = plt.figure(figsize=(20, 12.5))
    whole = figure.add_axes([0.04, 0.36, 0.88, 0.60])
    draw(whole, slice(None), slice(None), 40)
    whole.set_title("The starting ground: today's heights (ETOPO1) with Gibraltar and the Dardanelles closed. "
        "Metres above sea level; the black line is 0 m")
    whole.set_xlabel("degrees east")
    whole.set_ylabel("degrees north")
    figure.colorbar(plt.cm.ScalarMappable(norm=norm, cmap=cmap), cax=figure.add_axes([0.935, 0.36, 0.012, 0.60]),
        label="metres")

    # Close up: the land bridge.
    rows = slice(*np.flatnonzero((lat > 35.0) & (lat < 37.0))[[0, -1]])
    cols = slice(*np.flatnonzero((lon > -7.5) & (lon < -3.5))[[0, -1]])
    close = figure.add_axes([0.04, 0.04, 0.40, 0.26])
    part = draw(close, rows, cols, 15)
    lines = close.contour(lon[cols], lat[rows], part, levels=[-1500, -1000, -500, -200, -100], colors="black",
        linewidths=0.3, linestyles="solid")
    close.clabel(lines, fmt="%d", fontsize=7)
    close.set_title("Close up: the land bridge at Gibraltar")

    # The floor along the strait: the lowest ground at each longitude, before and after.
    profile = figure.add_axes([0.50, 0.04, 0.42, 0.26])
    profile.plot(lon[cols], before[in_strait][:, cols].min(axis=0), color="0.6", label="today")
    profile.plot(lon[cols], metres[in_strait][:, cols].min(axis=0), color="black", label="with the land bridge")
    profile.axhline(0.0, color="tab:blue", linewidth=0.8)
    profile.set_title("The lowest ground at each longitude through the strait, 35.5 to 36.5 N")
    profile.set_xlabel("degrees east")
    profile.set_ylabel("metres")
    profile.legend()
    figure.savefig(sys.argv[1], dpi=100)
    print("picture saved:", sys.argv[1])
