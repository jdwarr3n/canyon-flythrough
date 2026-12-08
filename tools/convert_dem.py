"""Turn each 16-bit TIFF in dems/grand_canyon/ into a plain binary file Godot can read.

Godot cannot read a 16-bit TIFF. Each .bin file is:
    width  (4 bytes, unsigned, little-endian)
    height (4 bytes, unsigned, little-endian)
    width * height heights, 2 bytes each, unsigned, little-endian,
    row by row from the north edge, each row from west to east.

Run from the repository folder:  python tools/convert_dem.py
"""

from pathlib import Path
import struct

import matplotlib.pyplot as plt
import numpy as np

DEM = Path(__file__).resolve().parent.parent / "dems" / "grand_canyon"

for tiff in sorted(DEM.glob("*.tiff")):
    heights = plt.imread(tiff)
    assert heights.ndim == 2 and heights.dtype == np.uint16, (tiff, heights.shape, heights.dtype)
    rows, cols = heights.shape
    out = tiff.with_suffix(".bin")
    with open(out, "wb") as f:
        f.write(struct.pack("<II", cols, rows))
        f.write(heights.astype("<u2").tobytes())
    print(f"{out.name}: {cols} wide x {rows} tall, heights {heights.min()} to {heights.max()}")
