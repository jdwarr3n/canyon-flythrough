"""Estimate the rock layers of the Grand Canyon from how steep its walls are.

Hard rock stands as cliffs and weak rock lies back as slopes and benches, so the
steepness of the walls at each height shows where one layer gives way to the next.
This is a rough estimate from the shape of the ground alone, not a geological map.

The result, dems/grand_canyon/gc_layers.bin, holds six surfaces on a grid ten times coarser than
the elevation data: the top of the rock (a surface stretched across the rims) and the
five boundaries between the six layers, each as a height in metres. The layout is:
    width, height, number of surfaces  (4 bytes each, unsigned, little-endian)
    then each surface: width * height heights, 4-byte floats, row by row from the north.

How it works:
  1. Cut the map into overlapping windows, WINDOW samples across. In each, work out
     the share of ground steeper than STEEP_DEGREES at each depth below the rim.
  2. Fit the six-layer pattern (LAYERS, below) to that profile: find the five
     boundary depths that match it best, without straying too far from the usual
     thickness of each layer.
  3. Pass a smooth surface through the depths found for each boundary.

Run from the repository folder:  python tools/fit_layers.py
"""

from pathlib import Path
import struct
import sys

import numpy as np
from scipy import ndimage
from scipy.interpolate import RBFInterpolator

DEM = Path(__file__).resolve().parent.parent / "dems" / "grand_canyon"

# The six layers, from the rim down: a name, the share of its ground that is steep,
# and its usual thickness in metres. The shares and thicknesses were measured in the
# west half of the map; the names are the published formations at about that depth.
LAYERS = [
    ("A", 0.03, 225.0),
    ("B", 0.18, 150.0),
    ("C", 0.02, 225.0),
    ("D", 0.28, 175.0),
    ("E", 0.11, 75.0),
    ("F", 0.35, None),     # the lowest layer goes on down
]
STEEP_DEGREES = 45.0
BAND = 25.0            # metres of depth in one band of the profile
BANDS = 64             # so the profile reaches 1,600 m below the rim
WINDOW = 200           # samples across a window: 6 km
STRIDE = 100           # samples from one window to the next
THICKNESS_WEIGHT = 40.0    # how strongly a layer is held to its usual thickness
LEAST_THICK = 30.0     # no layer is made thinner than this, in metres
SMOOTHING = 3000.0     # how smooth the fitted surfaces are; higher is smoother
COARSE = 10            # the surfaces are stored every this many samples


def load_real():
    with open(DEM / "gc_dem.bin", "rb") as f:
        cols, rows = struct.unpack("<II", f.read(8))
        return np.frombuffer(f.read(), dtype="<u2").reshape(rows, cols) / 10.0


def rim_surface(real):
    """A surface stretched across the rims: the same one tools/make_plateau.py uses."""
    rows, cols = real.shape
    coarse = real.reshape(rows // 10, 10, cols // 10, 10).max(axis=(1, 3))
    rim = ndimage.minimum_filter(ndimage.maximum_filter(coarse, 81, mode="nearest"), 81, mode="nearest")
    return ndimage.zoom(ndimage.gaussian_filter(rim, 8, mode="nearest"), 10, order=1)


def fit_window(share, weight):
    """Fits the six layers to one profile. Returns the five boundaries, as band
    numbers, and the cost of the fit. share[b] is the steep share in band b, and
    weight[b] says how much ground is in it."""
    levels = np.array([layer[1] for layer in LAYERS])
    usual = [layer[2] / BAND if layer[2] else None for layer in LAYERS]
    n = len(share)
    scale = 1.0
    best = None
    for attempt in range(3):
        # Prefix sums, so the cost of giving bands i..j to one layer is quick to get.
        w = np.concatenate([[0.0], np.cumsum(weight)])
        ws = np.concatenate([[0.0], np.cumsum(weight * share)])
        wss = np.concatenate([[0.0], np.cumsum(weight * share * share)])
        ends = np.arange(n + 1)
        cost = np.full((len(LAYERS), n + 1), np.inf)
        came_from = np.zeros((len(LAYERS), n + 1), dtype=int)
        for k in range(len(LAYERS)):
            level = scale * levels[k]
            for j in range(k + 1, n + 1):
                starts = ends[k:j] if k > 0 else ends[0:1]
                segment = (wss[j] - wss[starts]) - 2.0 * level * (ws[j] - ws[starts]) \
                    + level * level * (w[j] - w[starts])
                if usual[k] is not None:
                    segment = segment + THICKNESS_WEIGHT * ((j - starts - usual[k]) / usual[k]) ** 2
                before = cost[k - 1, starts] if k > 0 else np.zeros(1)
                total = before + segment
                pick = int(np.argmin(total))
                cost[k, j] = total[pick]
                came_from[k, j] = starts[pick]
        boundaries = []
        j = n
        for k in range(len(LAYERS) - 1, 0, -1):
            j = came_from[k, j]
            boundaries.append(j)
        boundaries = boundaries[::-1]
        best = (boundaries, cost[-1, n])
        # How steep this window is overall, compared with the pattern: refit with that.
        predicted = np.zeros(n)
        edges = [0] + boundaries + [n]
        for k in range(len(LAYERS)):
            predicted[edges[k]:edges[k + 1]] = levels[k]
        scale = float(np.clip((weight * share * predicted).sum() / max((weight * predicted ** 2).sum(), 1e-9), 0.3, 3.0))
    return best


def smooth_surface(points, values, grid_x, grid_y):
    surface = RBFInterpolator(points / 1000.0, values, kernel="thin_plate_spline", smoothing=SMOOTHING / 1000.0)
    grid = np.column_stack([grid_x.ravel(), grid_y.ravel()]) / 1000.0
    return surface(grid).reshape(grid_x.shape)


def main():
    real = load_real()
    rows, cols = real.shape
    rim = rim_surface(real)
    gy, gx = np.gradient(real, 30.0)
    steep = np.degrees(np.arctan(np.hypot(gx, gy))) > STEEP_DEGREES

    # Step 1 and 2: a profile and a fit in every window.
    found = []     # (centre column, centre row, the five boundary depths, which were seen)
    for row0 in range(0, rows - WINDOW + 1, STRIDE):
        for col0 in range(0, cols - WINDOW + 1, STRIDE):
            window = (slice(row0, row0 + WINDOW), slice(col0, col0 + WINDOW))
            datum = float(np.median(rim[window]))
            band = ((datum - real[window]) // BAND).astype(int)
            inside = (band >= 0) & (band < BANDS)
            count = np.bincount(band[inside], minlength=BANDS).astype(float)
            steep_count = np.bincount(band[inside], weights=steep[window][inside], minlength=BANDS)
            deepest = np.nonzero(count >= 200)[0]
            if len(deepest) == 0 or (deepest.max() + 1) * BAND < 400.0:
                continue       # not enough canyon in this window to see any layers
            # Bands deeper than the canyon is here have no ground in them and no weight,
            # so the layers below the floor are placed by their usual thickness alone.
            floor = deepest.max() + 1
            share = steep_count / np.maximum(count, 1.0)
            weight = np.where(count >= 200, np.minimum(count, 4000.0), 0.0)
            boundaries, _ = fit_window(share, weight)
            # A boundary counts as seen only if there is ground in the two bands either
            # side of it. The others are left out of the surfaces.
            seen = [2 <= b <= floor - 2 for b in boundaries]
            centre = (col0 + WINDOW / 2.0, row0 + WINDOW / 2.0)
            rim_here = rim[int(centre[1]), int(centre[0])]
            depths = [rim_here - (datum - b * BAND) for b in boundaries]
            found.append((centre[0], centre[1], depths, seen))
    print(f"{len(found)} windows had enough canyon to fit")

    # Step 3: a smooth surface through each boundary's depths.
    coarse_x, coarse_y = np.meshgrid(
        np.arange(cols // COARSE) * COARSE + COARSE / 2.0, np.arange(rows // COARSE) * COARSE + COARSE / 2.0)
    rim_coarse = rim[COARSE // 2::COARSE, COARSE // 2::COARSE]
    usual_depth = np.cumsum([layer[2] for layer in LAYERS[:-1]])
    surfaces = [rim_coarse]
    rng = np.random.default_rng(665)
    print(f"{'boundary':<10}{'windows':>8}{'usual':>8}{'mean':>8}{'west':>8}{'east':>8}{'spread':>8}{'check':>8}")
    for k in range(len(LAYERS) - 1):
        points = np.array([[x, y] for x, y, depths, seen in found if seen[k]])
        values = np.array([depths[k] for x, y, depths, seen in found if seen[k]])
        # The check: fit without a fifth of the windows, and see how far off they come out.
        held = rng.random(len(values)) < 0.2
        guess = RBFInterpolator(points[~held] / 1000.0, values[~held], kernel="thin_plate_spline",
            smoothing=SMOOTHING / 1000.0)(points[held] / 1000.0)
        check = float(np.sqrt(np.mean((guess - values[held]) ** 2)))
        depth = smooth_surface(points, values, coarse_x, coarse_y)
        # Keep the depth within reach of the usual one, and the layers in order.
        depth = np.clip(depth, 0.5 * usual_depth[k], 1.7 * usual_depth[k])
        boundary = np.minimum(rim_coarse - depth, surfaces[-1] - LEAST_THICK)
        surfaces.append(boundary)
        west = values[points[:, 0] < cols / 2].mean()
        east = values[points[:, 0] >= cols / 2].mean()
        name = f"{LAYERS[k][0]} / {LAYERS[k + 1][0]}"
        print(f"{name:<10}{len(values):>8}{usual_depth[k]:>8.0f}{values.mean():>8.0f}{west:>8.0f}{east:>8.0f}"
              f"{values.std():>8.0f}{check:>8.0f}")
    print("depths in metres below the rim; spread is the standard deviation over the windows;")
    print("check is how far off the left-out windows came, root mean square")

    stack = np.stack(surfaces).astype("<f4")
    with open(DEM / "gc_layers.bin", "wb") as f:
        f.write(struct.pack("<III", stack.shape[2], stack.shape[1], stack.shape[0]))
        f.write(stack.tobytes())
    print(f"gc_layers.bin: {stack.shape[0]} surfaces, {stack.shape[2]} wide x {stack.shape[1]} tall")

    if "--picture" in sys.argv:
        import matplotlib
        matplotlib.use("Agg")
        import matplotlib.pyplot as plt
        figure, axes = plt.subplots(2, 3, figsize=(18, 8))
        for k, axis in enumerate(axes.ravel()[:5]):
            picture = axis.imshow(rim_coarse - surfaces[k + 1], cmap="viridis")
            points = np.array([[x, y] for x, y, depths, seen in found if seen[k]])
            axis.scatter(points[:, 0] / COARSE, points[:, 1] / COARSE, s=4, c="white")
            axis.set_title(f"depth of boundary {LAYERS[k][0]} / {LAYERS[k + 1][0]} below the rim, m")
            figure.colorbar(picture, ax=axis)
        axes.ravel()[5].imshow(real[::COARSE, ::COARSE], cmap="terrain")
        axes.ravel()[5].set_title("the real ground")
        figure.tight_layout()
        figure.savefig(sys.argv[sys.argv.index("--picture") + 1], dpi=70)


main()
