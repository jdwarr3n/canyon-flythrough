# Canyon flythrough

Fly a plane over the Grand Canyon. The terrain is the elevation data from COMP 665
(Practice 5, Projects 12 and 13), drawn as a triangle mesh in the Godot game engine:
3000 × 2000 samples, about 12 million triangles. The rock is coloured in layers by
height. On the `erosion` branch the canyon starts filled in, as a plateau, and a river
and rain cut it out again while you fly, simulated on the graphics card.

It was built live in the last class meeting of Fall 2026 by prompting Claude.
[notes.md](notes.md) has the prep notes (where the data comes from, the scale, the plan)
and an account of what was built in class.

## Run it

1. Install [Godot 4.7](https://godotengine.org/download) (the standard version, not .NET).
2. Download this repository: the green **Code** button on GitHub, then **Download ZIP**,
   and unzip it. Or clone it with git.
3. Start Godot, click **Import**, and pick the `project.godot` file in the folder.
4. Press **F5** to run.

You start at rest just west of the notch where the river leaves the map, facing east up the river; press the Up arrow to move. The ground appears piece by
piece over several seconds, nearest ground first. You can fly while it builds.

## Controls

| Key | What it does |
|---|---|
| W / S | Nose down / nose up |
| A / D | Roll left / right. Banking turns the plane. |
| Up / Down arrow | Faster / slower |
| Space | Hold to level off |
| R | Back to the start |
| Esc | Quit |

The panel at the bottom shows your speed, your altitude above sea level and your compass
heading. The map in the lower right shows where you are; north is at the top.

There is no gravity and nothing stops you from flying through the ground.

## Erosion

You start over a plateau: the canyon filled back in, with only a faint print of where
the river and its side streams ran. Press Q. A river comes in at the south-east corner
and runs to the west edge, where a notch in the edge is already cut down to the height
of the real river. The flowing water cuts the ground. The cutting starts at the notch
and works its way upstream, and the walls fall back behind it. Every so often there is
a wet period: it rains everywhere, streams run down the sides, and they cut the side
canyons.

| Key | What it does |
|---|---|
| Q | Start or stop |
| E | Reset: the plateau again, dry, the clock back to 0, stopped |
| V | Rain on / off. While it is on, rain falls everywhere and nothing dries. While it is off, still water dries up at the same rate. |
| B | Switch the ground between its rock colours and the colours of the estimated rock layers (see [layer-notes.md](layer-notes.md)) |
| Left / Right arrow | Slower / faster, from 1 to 1,200 steps a second |

The panel in the top right shows the time in millions of years, the speed, and whether
it is a wet period. About 5 million years, 50,000 steps, gives a canyon about 1,100 m
deep. At the top speed that takes under a minute. The map in the lower right changes as
the ground is cut. You fly as usual whether the simulation is running or stopped.

**This is for looking at, not for predicting.** These parts are invented or exaggerated:

- **The clock.** Each step is called 100 years. The water really moves in half-second
  steps, and the cutting is sped up to match.
- **The plateau.** It is a smooth slope made by `tools/make_plateau.py`, not the real
  land before the canyon.
- **The river and the rain.** The river carries 40 times the water of the real
  Colorado, and the rain is far heavier than real rain, so both show from the air.
- **The rock that is cut.** It vanishes. Nothing is carried downstream or laid down.

The rock is in level layers, the ones the colours show. Hard layers cut slowly and stand
as cliffs; soft layers cut quickly and lie back as slopes. That is what gives the walls
their steps.

To get the real canyon with one fall of rain instead, as on the `main` branch, open
`scripts/main.gd`, load `gc_dem.bin` as `DEM_FILE`, and set `ERODE` to `false`.

Water deeper than 0.2 m is drawn as a see-through surface; thinner water is not drawn.
At the shore the surface stays flat and runs into the bank, so the shoreline is where
the water meets the ground.

**How it works.** The water is a second height map: the depth of water on every sample.
Its surface is the ground plus the water, drawn as a see-through copy of the terrain
mesh. The water moves by the "virtual pipes" model: imagine a pipe from every sample to
each of its four neighbours, each remembering how fast water flows through it. Every
step, the difference in water surface height speeds the flow up or slows it down, so
water builds up speed down a river the way real water does. This runs in a compute
shader, `shaders/rain.glsl`, with one thread for each of the 6 million samples, in three
passes: first each sample updates the flow in its four pipes; then each sample adds up
what flows in and out; then each sample's ground is cut. The cut grows with how fast
the water moves and how steeply its surface slopes, and there is none below a
threshold, so a thin sheet of rain on flat ground cuts nothing. The ground is never cut
below its lowest neighbour, so water does not dig holes. After the cut, ground steeper
than its rock layer can stand falls away.

## layer-viz: the rock layers

A second flythrough, over the real canyon, that colours the ground by rock layer and
lets you peel the layers off from the top. In the Godot editor, open
`scenes/layer_viz.tscn` and press **F6**. Flying is the same.

| Key | What it does |
|---|---|
| Right / Left arrow | Peel a layer off / put one back |
| 0 to 5 | Peel that many layers |
| G | The outline of the ground that was peeled away, as white lines, on / off |
| B | Steps through the six surfaces one at a time, then none: the top of the uppermost layer, then the five boundaries between layers. The surface is a grid of lines in a lighter shade of the layer under it, hidden where the ground lies over it. A line of the same colour in the legend, above that layer, marks it. |
| F | Everything as wireframe, on / off |

The six layers are an estimate made by `tools/fit_layers.py` from how steep the canyon
walls are at each height: hard rock stands as cliffs and weak rock lies back as slopes.
The names are the published formations at about the same depth below the rim. It is a
rough estimate from the shape of the ground, not a geological map: the upper two
boundaries are good to about 70 to 90 m and the lower three to about 120 to 170 m.

## If it runs slowly

The full canyon needs a reasonably good graphics card. On a slower laptop, fly over one
of the two regions from Project 12 instead. Open `scripts/main.gd` and move the `#` so that a
region is the file that loads:

```gdscript
# const DEM_FILE := "res://dem/gc_plateau.bin"
const DEM_FILE := "res://dem/gc_dem_region1.bin"
```

Also set `ERODE` to `false` there: the erosion is set up for the full canyon only.

Each region is 500 × 500 samples: 15 km on a side and about half a million triangles.

## Things to change

All of these are constants near the top of a file.

| To change | File | Constant |
|---|---|---|
| Which terrain loads | `scripts/main.gd` | `DEM_FILE` |
| How much the heights are stretched (1.0 is real; 2.6 is the Week 12 plotly look) | `scripts/main.gd` | `EXAGGERATION` |
| The starting speed | `scripts/plane.gd` | `speed` |
| The top speed | `scripts/plane.gd` | `MAX_SPEED` |
| How quickly the plane pitches, rolls and turns | `scripts/plane.gd` | `PITCH_RATE`, `ROLL_RATE`, `BANK_TURN_RATE` |
| The rock colours and the heights where the layers change | `shaders/terrain.gdshader` | the `layer(...)` lines |
| Whether the ground is cut | `scripts/main.gd` | `ERODE` |
| How much water the river brings | `scripts/main.gd` | `RIVER_FLOW` |
| How hard it rains while the rain is on, and how fast still water dries while it is off | `scripts/main.gd` | `RAIN_MM_PER_STEP` |
| How fast water cuts, and the weakest flow that cuts | `scripts/main.gd` | `ERODIBILITY`, `CUT_THRESHOLD` |
| How hard each rock layer is and how steep it stands | `shaders/rain.glsl` | `rock_at` |
| The shape of the starting plateau | `tools/make_plateau.py` | the constants at the top |
| How deep the rain starts, with `ERODE` off | `scripts/main.gd` | `RAIN_METRES` |
| How long one step is, in simulated seconds | `scripts/main.gd` | `TIME_STEP` |
| How quickly the flow slows down | `scripts/main.gd` | `FRICTION` |
| How deep water must be to show as a surface | `scripts/main.gd` | `SURFACE_METRES` |
| The colour of the water | `shaders/water.gdshader` | `ALBEDO` |

One Godot unit is one sample of the data, which is 30 m on the ground. East is +X,
south is +Z and up is +Y.

## What is in the repository

| File | What it is |
|---|---|
| `project.godot` | The Godot project file: open this one |
| `scenes/main.tscn` | The scene Godot runs; it holds `scripts/main.gd` |
| `scripts/main.gd` | Loads the heights, builds the mesh in tiles, runs the water and the erosion, makes the clock and the controls panel |
| `scripts/plane.gd` | The flying camera, the speed, altitude and heading panel, and the minimap |
| `shaders/terrain.gdshader` | Colours the rock by height and steepness, on the graphics card |
| `shaders/rain.glsl` | The compute shader that moves the water one step and cuts the ground |
| `shaders/minimap.gdshader` | Colours the minimap from the ground heights and the water |
| `shaders/water.gdshader` | Draws the water surface |
| `scenes/layer_viz.tscn`, `scripts/layer_viz.gd` | layer-viz, the flythrough that shows the rock layers |
| `shaders/layer_viz.gdshader`, `shaders/layer_wire.gdshader`, `shaders/layer_sheet.gdshader` | Colour the ground by layer and peel it; draw the outline; draw the boundary surfaces |
| `dem/gc_layers.bin` | The six layer surfaces, made by `tools/fit_layers.py` |
| `tools/fit_layers.py` | The Python script that estimates the layers from the steepness of the walls |
| `dem/*.bin` | The heights, in a plain binary form that Godot can read |
| `dem/*.tiff` | The same heights as the TIFF files from the course |
| `tools/convert_dem.py` | The Python script that made the `.bin` files from the TIFFs |
| `tools/make_plateau.py` | The Python script that made `dem/gc_plateau.bin`, the filled-in canyon |
| `notes.md` | The prep notes and what was built in class |

You do not need Python to run the flythrough; the `.bin` files are already here.
