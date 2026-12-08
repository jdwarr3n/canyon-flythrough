# Canyon flythrough

Fly a plane over the Grand Canyon. The terrain is the elevation data from COMP 665
(Practice 5, Projects 12 and 13), drawn as a triangle mesh in the Godot game engine:
3000 × 2000 samples, about 12 million triangles.

It opens on the real canyon, to fly over. Press X and it rains; the water gathers into
streams and runs off the map. There are three more examples, in which water cuts the
ground while you fly, simulated on the graphics card:

| Example | What happens |
|---|---|
| `real_canyon` | The real canyon. It starts dry; rain drains and cuts nothing. This is the one that runs first. |
| `grand_canyon` | The canyon starts filled in, as a plateau, and a river and rain cut it out again |
| `noise_plateau` | A river finds its own way across random bumpy ground with a slight tilt |
| `mediterranean` | The Atlantic pours through a notch at Gibraltar and floods the dry Mediterranean |

The erosion is experimental. [erosion-notes.md](erosion-notes.md) explains how it was
designed and what it gets wrong.

The flythrough was built live in the last class meeting of Fall 2026 by prompting
Claude; the water and the erosion came after. [notes.md](notes.md) has the prep notes
(where the data comes from, the scale, the plan) and an account of what was built in
class. Three tags mark the class versions: `class-start` is the data and notes the
class began with, `class-end` is the flythrough as pushed during class, and
`class-cleaned` is that tidied up afterwards.

## Run it

1. Install [Godot 4.7](https://godotengine.org/download) (the standard version, not .NET).
2. Download this repository: the green **Code** button on GitHub, then **Download ZIP**,
   and unzip it. Or clone it with git.
3. Start Godot, click **Import**, and pick the `project.godot` file in the folder.
4. Press **F5** to run.

You start at rest, high up, looking down at the place where the action starts; press
the Up arrow to move. The ground appears piece by piece over several seconds, nearest
ground first. You can fly while it builds.

## Examples

Each example is a file of settings in `examples/`: which map it loads and what happens
on it. **F5 runs the one named by `EXAMPLE` at the top of `scripts/main.gd`**, which is
`real_canyon`. Change that name to `grand_canyon`, `noise_plateau` or `mediterranean`
to run another. From a terminal you can name it without editing anything:

    godot --path . -- --example=grand_canyon

To make your own example, copy one of the `.cfg` files, give it a new name, and change
the settings. What each setting means is written beside its variable near the top of
`scripts/main.gd`. A setting that is missing or misspelt stops the run with a message
that names it.

## Controls

| Key | What it does |
|---|---|
| W / S | Nose down / nose up |
| A / D | Roll left / right. Banking turns the plane. |
| Up / Down arrow | Faster / slower |
| Space | Hold to level off |
| R | Back to the start |
| Tab | Hide or show the list of flying keys |
| Esc | Quit |

The panel at the bottom shows your speed, your altitude above sea level and your compass
heading. The map in the lower right shows where you are; north is at the top.

There is no gravity and nothing stops you from flying through the ground.

## The real canyon example

The real Grand Canyon, dry, with the erosion off. You start at rest above the south
rim near the middle of the map, looking east along the canyon. Fly around.

Press Q to start the simulation and X for rain. The rain gathers into streams, runs
down the side canyons into the river, and leaves over the edges of the map. Switch the
rain off and the still water dries up. The clock shows days of the water's own time.

Z switches erosion on, and the water then cuts the real canyon further, by the rules
of the Grand Canyon example below. This has not been tried.

## The Grand Canyon example

You start off the map, west of it and high up, looking down at the place where the
river leaves. The canyon is filled back in: a plateau with only a faint print of where
the river and its side streams ran, and the river already lying along its course.

Press Q. The river runs from the south-east corner to the west edge and pours off it.
The water going over the edge cuts a notch there. A gorge works its way upstream from
the notch, and its walls fall back in steps of cliff and slope. Press X for rain: lakes
fill, the rivers swell, and the runoff cuts branching side canyons.

| Key | What it does |
|---|---|
| Q | Start or stop |
| E | Reset: the plateau again, the clock back to 0, the rain off, stopped |
| Z | Erosion on / off. While it is off the ground does not change; the river and the rain go on. |
| X | Rain on / off. While it is on, rain falls everywhere and nothing dries. While it is off, still water dries up at the same rate. |
| C | Switch the ground between its rock colours and the colours of the estimated rock layers (see [layer-notes.md](layer-notes.md)) |
| Left / Right arrow | Slower / faster, from 1 to 3,000 steps a second |

The panel in the bottom left shows the time in millions of years, and a row for each
of these keys with its state now: whether the simulation is running, whether the
erosion and the rain are on, the speed, and which colours the ground is in. At the top
speed a million years on the clock takes about 5 seconds, and a clear gorge takes a
few minutes. The map in the lower right changes as the ground is cut. You fly as
usual whether the simulation is running or stopped.

**This is for looking at, not for predicting.** These parts are invented or exaggerated:

- **The clock.** Each step is called 100 years. The water really moves in half-second
  steps, and the cutting rate was tuned by eye.
- **The plateau and the river's course.** The plateau is a smooth slope made by
  `tools/make_plateau.py`, not the real land before the canyon. The print of the real
  canyon in it is why the river follows its real course.
- **The river and the rain.** The river carries about three and a half times the water
  of the real Colorado, and the rain is far heavier than real rain.
- **The rock that is cut.** It vanishes. Nothing is carried downstream or laid down.
- **How deep it goes.** Given long enough, the notch cuts down to sea level. The real
  canyon floor here is at about 500 m.

The rock is in six layers, estimated from how steep the real canyon's walls are at each
depth. Hard layers cut slowly and stand as cliffs; soft layers cut quickly and lie back
as slopes. That is what gives the walls their steps. The rock colours follow the same
layers.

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
lower than a small step above its lowest neighbour, so water digs neither holes nor
flat floors. After the cut, ground steeper than its rock layer can stand falls away.
On the west edge, where water runs off the map, the edge is cut by the water leaving
over it.

## The noise plateau example

The ground is random bumps on a plain that tilts slightly down to the west. Nothing of
any real landscape is in it, and it starts dry. A river comes in at the middle of the
east edge. Press Q and watch whether it finds a way across: it does, and after about
4 to 10 million years on the clock it has cut itself a canyon. Press X for rain and
more rivers form, running west side by side.

For rain alone, set `river_flow` to `0.0` in `examples/noise_plateau.cfg`. With no big
river, every small stream cuts, and the plateau turns into badlands.

The rock layers here are borrowed from the Grand Canyon, so the colours and the
cliffs follow geology that this invented ground knows nothing about.

## The Mediterranean example

About five million years ago the Mediterranean was cut off from the Atlantic and
mostly dried up. Then the Atlantic broke through at Gibraltar and refilled it, in what
may have been a flood lasting months to a couple of years.

The map is the whole basin, from the Atlantic to the Levant, at 1.4 km a sample, with
heights drawn ten times taller than they are. The heights are today's (NOAA's ETOPO1),
with Gibraltar closed by a land bridge that has one notch in it, 4 km wide and 30 m
below sea level. The Atlantic is held at sea level. Press Q and it pours through the
notch. The clock shows days of the water's own time. In one run the western basin was
filling after about 12 days and most of the Mediterranean had filled by 130 days.

The map in the lower right shows water in blue and dry ground in browns and reds, so
you can watch the basins fill one after another. C shows the ground in level bands
2 km thick, with a band edge at sea level, which helps in judging heights.

**This is for looking at, not for predicting.** In particular:

- **The water goes through the notch too fast.** The water model does not slow
  shallow water down the way a real channel does, so the basin fills sooner than
  it should.
- **How fast the notch is cut is a guess.** It was raised until the cutting showed.
- **The ground is today's.** Five million years of mud and salt are still on the sea
  floor, and only the land bridge is invented.
- **East-west distances are a little off away from 38 degrees north,** by up to 12%,
  because the map is a plain grid of latitude and longitude.
- **Rain does nothing here.** X changes the label and no water falls.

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
of the two regions from Project 12 instead. Copy `examples/grand_canyon.cfg`, and in the
copy change these lines:

```
dem_file = "res://dems/grand_canyon/gc_dem_region1.bin"
erode = false
```

Also set `river_file` to `""` and `river_flow` to `0.0`, as the river's course is for
the full canyon. Then name your copy as `EXAMPLE` in `scripts/main.gd`. It starts dry:
press X for rain. This has not been tried.

Each region is 500 × 500 samples: 15 km on a side and about half a million triangles.

## Things to change

Settings in an example file, such as `examples/grand_canyon.cfg`:

| To change | Setting |
|---|---|
| Which terrain loads | `dem_file` |
| How much the heights are stretched (1.0 is real) | `exaggeration` |
| Whether the ground is cut at the start (Z switches it) | `erode` |
| Where the river comes in, and how much water it brings | `river_source`, `river_flow` |
| How hard it rains while the rain is on, and how fast still water dries while it is off | `rain_mm_per_step` |
| How fast water cuts, and the weakest flow that cuts | `erodibility`, `cut_threshold` |
| Which edges water runs off: `"none"`, `"west"` or `"all"` | `open_edges` |
| How much of the west side is ocean, held at sea level | `ocean_cols` |
| How long one step is, in simulated seconds | `time_step` |
| Whether the clock shows days or millions of years | `clock_in_days` |

Constants near the top of a file:

| To change | File | Constant |
|---|---|---|
| The starting speed | `scripts/plane.gd` | `speed` |
| The top speed | `scripts/plane.gd` | `MAX_SPEED` |
| How quickly the plane pitches, rolls and turns | `scripts/plane.gd` | `PITCH_RATE`, `ROLL_RATE`, `BANK_TURN_RATE` |
| The rock colours and the heights where the layers change | `shaders/terrain.gdshader` | the `layer(...)` lines |
| How hard each rock layer is and how steep it stands | `shaders/rain.glsl` | `rock_at` |
| The shape of a starting map | `tools/make_plateau.py`, `tools/make_noise_plateau.py`, `tools/make_mediterranean.py` | the constants at the top |
| How quickly the flow slows down | `scripts/main.gd` | `FRICTION` |
| How deep water must be to show as a surface | `scripts/main.gd` | `SURFACE_METRES` |
| The colour of the water | `shaders/water.gdshader` | `ALBEDO` |

One Godot unit is one sample of the data: 30 m on the ground for the canyon, 1.4 km for
the Mediterranean. East is +X, south is +Z and up is +Y.

## What is in the repository

| File | What it is |
|---|---|
| `project.godot` | The Godot project file: open this one |
| `scenes/main.tscn` | The scene Godot runs; it holds `scripts/main.gd` |
| `examples/*.cfg` | The settings of each example |
| `scripts/main.gd` | Loads the heights, builds the mesh in tiles, runs the water and the erosion, makes the clock and the controls panel |
| `scripts/plane.gd` | The flying camera, the speed, altitude and heading panel, and the minimap |
| `shaders/terrain.gdshader` | Colours the rock by height and steepness, on the graphics card |
| `shaders/rain.glsl` | The compute shader that moves the water one step and cuts the ground |
| `shaders/minimap.gdshader` | Colours the minimap from the ground heights and the water |
| `shaders/water.gdshader` | Draws the water surface |
| `scenes/layer_viz.tscn`, `scripts/layer_viz.gd` | layer-viz, the flythrough that shows the rock layers |
| `shaders/layer_viz.gdshader`, `shaders/layer_wire.gdshader`, `shaders/layer_sheet.gdshader` | Colour the ground by layer and peel it; draw the outline; draw the boundary surfaces |
| `dems/grand_canyon/gc_layers.bin` | The six layer surfaces, made by `tools/fit_layers.py` |
| `tools/fit_layers.py` | The Python script that estimates the layers from the steepness of the walls |
| `dems/grand_canyon/*.bin` | The heights, in a plain binary form that Godot can read |
| `dems/grand_canyon/*.tiff` | The same heights as the TIFF files from the course |
| `tools/convert_dem.py` | The Python script that made the `.bin` files from the TIFFs |
| `tools/make_plateau.py` | The Python script that made `dems/grand_canyon/gc_plateau.bin`, the filled-in canyon |
| `tools/make_noise_plateau.py` | The Python script that made `dems/noise_plateau/noise_plateau.bin` |
| `tools/make_mediterranean.py` | The Python script that made the Mediterranean map and its layers, in `dems/mediterranean/`, from NOAA's ETOPO1 heights, which it downloads to `dems/mediterranean/etopo/` |
| `tools/make_gibraltar.py`, `dems/gibraltar/` | An earlier try: the strait alone, drawn by formula. No example uses it. |
| `notes.md` | The prep notes and what was built in class |
| `erosion-notes.md` | How the erosion was designed, what matched the real canyon and what did not |
| `layer-notes.md` | How the rock layers were estimated, and how far to trust them |
| `dems/grand_canyon/gc_plateau.bin`, `dems/grand_canyon/gc_river.bin` | The starting plateau and the river's course on it, made by `tools/make_plateau.py` |

You do not need Python to run the flythrough; the `.bin` files are already here.
