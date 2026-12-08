# Layer notes

How the rock layers in layer-viz are estimated, and how far to trust them.

## The short version

The Grand Canyon's walls are made of level layers of rock. Hard layers stand as cliffs
and weak layers lie back as slopes and benches. So the steepness of the walls at each
depth shows where one layer gives way to the next.

The method uses only the course's elevation data (`dems/grand_canyon/gc_dem.bin`). It has three steps:

1. Work out how steep the real ground is everywhere.
2. Find the layer boundaries from where the steepness changes with depth, in small
   windows across the canyon.
3. Make a height map for each boundary by fitting a smooth surface through those
   findings and filling in everywhere else.

The result is six surfaces: the top of the rock and the five boundaries between six
layers. layer-viz colours the real canyon by those layers and lets you peel them off.

This is an estimate from the shape of the ground. It is not a geological map, and no
geological data goes into it.

## The six layers

The layers were found from steepness. The names are the published formations that lie
at about the same depth below the rim; they were matched afterwards and are not part
of the fit.

| Layer | Usual depth below the rim | Share of ground steeper than 45° | Character | Published formations at about that depth |
|---|---|---|---|---|
| A | 0–225 m | about 3% | rim cap | Kaibab and Toroweap |
| B | 225–375 m | about 18% | upper cliff | Coconino Sandstone |
| C | 375–600 m | about 2% | the bench | Hermit and upper Supai |
| D | 600–775 m | about 28% | main cliff | Lower Supai and Redwall |
| E | 775–850 m | about 11% | ledge | Muav and Bright Angel |
| F | below 850 m | about 35% | inner gorge | Tapeats and basement |

The pattern is cliff, bench, cliff, then steep rock down to the river. The bench is a
known feature of the western canyon, called the Esplanade.

One mismatch with the published sequence: the Kaibab is described as a cliff at the
rim, and layer A measures as gentle. The top band is mostly plateau surface, so a thin
rim cliff is averaged away.

## Step 1: steepness

The slope of the ground is computed at every sample of the elevation data, from the
heights of its neighbours. A sample counts as steep if its slope is over 45°.

A sample is 30 m across, so the data flattens cliffs: a sheer 100 m cliff shows as 73°
at most.

## Step 2: the rim surface

Layers are measured by depth below the rim, not by height above sea level. The land
rises to the east and the layers rise with it, so the same layer sits at different
heights in different places. Measured by height, the pattern blurs; measured by depth
below the rim, it lines up.

The rim surface is the real ground with the canyon bridged over. It is made on a grid
ten times coarser than the data (300 m a sample):

1. At every sample, take the highest ground within about 12 km. This lifts everything
   to the level of the nearby rims.
2. At every sample of that, take the lowest value within about 12 km. This settles the
   surface back onto the plateau, but leaves the canyon filled.
3. Smooth the result.

On the intact plateau the rim surface is close to the real ground. Over the canyon it
is a lid stretched from rim to rim: interpolation, with nothing in the data to say the
land was ever exactly there.

## Step 3: finding the boundaries in each window

The map is cut into overlapping windows 6 km across. In each window:

1. Group the ground into bands 25 m deep, by depth below the rim, and work out the
   share of steep ground in each band. This is the window's steepness profile.
2. Fit the six-layer pattern from the table to that profile. The fit chooses the five
   boundary depths that match the profile best. Each layer is drawn toward its usual
   thickness, but can depart from it where the profile says so.
3. Keep a boundary only if the window has ground in the bands on both sides of it.
   Where the canyon is too shallow to reach a layer, the window says nothing about it.

Of 551 windows on the map, 368 had enough canyon to fit.

## Step 4: a height map for each boundary

For each boundary, a smooth surface is fitted through the depths found in the windows
that saw it. That surface gives a depth everywhere on the map, including under the
plateau, where no wall exposes the layers. The boundary's height is the rim surface
minus that depth.

So a boundary is neither a level plane nor a fixed distance below the rim. Its depth
varies across the map. The C / D boundary, for example, runs from 333 m to 793 m below
the rim.

Two rules keep the result sensible: a boundary's depth stays between 0.5 and 1.7 times
its usual value, and every layer is at least 30 m thick.

## How good it is

As a check, a fifth of the windows were left out of the surface fit, and the surface
was compared with what those windows found.

| Boundary | Windows that see it | Mean depth below the rim | Check error |
|---|---|---|---|
| A / B | 354 | 169 m | 71 m |
| B / C | 363 | 355 m | 89 m |
| C / D | 219 | 588 m | 135 m |
| D / E | 204 | 801 m | 165 m |
| E / F | 131 | 892 m | 122 m |

What to take from this:

- **The order of the layers is the firm result.** Cliff, bench, cliff, gorge shows up
  two independent ways, and it agrees with the published sequence.
- **The boundary heights are rough.** The errors are 70–170 m, and the layers are only
  75–225 m thick.
- **Most of the variation across the map is probably noise.** The fitted surfaces
  predict the left-out windows only a little better than a constant depth would.
- **Layers are pinched in places.** Layers B, D and E come down to the 30 m minimum
  somewhere. There the surfaces tried to cross and were held apart.
- **The east fits worst.** The published geology says the layers differ there, and the
  pattern used for the fit was measured in the west.

The values in the file are of three grades, and neither the file nor the viewer marks
which is which:

1. **Measured:** along the canyon walls, where the steepness shows the layers.
2. **Interpolated:** over the canyon, hung from the lid between the rims.
3. **Filled in:** under the plateau, from the smooth surface alone. Nothing tests these.

The check error covers only the first grade.

One more caution. The six-layer pattern was measured from the same elevation data it
is then fitted to. The fit shows the pattern is consistent across the map; it cannot
show the pattern is right.

## Reading layer-viz

- **The colours on the canyon** come from the six surfaces alone. A point of ground
  takes the colour of the layer whose boundaries it lies between.
- **The dark lines on the walls** are where a boundary meets the ground.
- **Right and Left** peel layers off the top, or put them back. Peeling cuts the ground
  down to the top of the next layer wherever it stood higher.
- **B** steps through the six surfaces one at a time: the top of the uppermost layer,
  then the five boundaries. The surface is drawn as a grid in a lighter shade of the
  layer under it, and is hidden where rock lies over it. A line of the same colour in
  the legend, above that layer's row, marks the surface on view.
- **G** shows the ground that peeling removed, as a white outline.

The erosion flythrough does not use these layers yet. It still colours and erodes its
rock by height above sea level, with bands guessed before this work.

## Files

| File | What it is |
|---|---|
| `tools/fit_layers.py` | Makes the layer surfaces from the elevation data |
| `dems/grand_canyon/gc_layers.bin` | The six surfaces, on a 300 × 200 grid, as heights in metres |
| `scenes/layer_viz.tscn`, `scripts/layer_viz.gd` | The viewer |
| `shaders/layer_viz.gdshader` | Colours the ground by layer and peels it |
| `shaders/layer_sheet.gdshader`, `shaders/layer_wire.gdshader` | Draw the boundary grids and the outline |

To remake the surfaces, run `python tools/fit_layers.py` from the repository folder.
It needs numpy and scipy, and takes about half a minute. The settings are the constants
at the top of the script.
