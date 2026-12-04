# Canyon flythrough

Fly a plane over the Grand Canyon. The terrain is the elevation data from COMP 665
(Practice 5, Projects 12 and 13), drawn as a triangle mesh in the Godot game engine:
3000 × 2000 samples, about 12 million triangles. The rock is coloured in layers by
height. Rain can fall on the whole canyon at once and drain downhill, simulated on the
graphics card.

It was built live in the last class meeting of Fall 2026 by prompting Claude.
[notes.md](notes.md) has the prep notes (where the data comes from, the scale, the plan)
and an account of what was built in class.

## Run it

1. Install [Godot 4.7](https://godotengine.org/download) (the standard version, not .NET).
2. Download this repository: the green **Code** button on GitHub, then **Download ZIP**,
   and unzip it. Or clone it with git.
3. Start Godot, click **Import**, and pick the `project.godot` file in the folder.
4. Press **F5** to run.

You start at the south edge, above the rim, flying north. The canyon appears piece by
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

## Rain

The canyon starts covered in 10 m of rain, with the water stopped. Press Q and it
flows downhill, fills the side canyons and the main canyon, and runs
off the edges of the map. Water in a dip with no way out stays there as a pond, until
it evaporates.

| Key | What it does |
|---|---|
| Q | Start or stop the water |
| E | Reset: 10 m of rain everywhere, the clock back to 0, stopped |
| Left / Right arrow | Slower / faster, from 1 to 1,200 steps a second |

Each step is half a second of simulated time. The panel in the top right shows the
simulated time in hours, the speed, and the step count. You fly as usual whether
the water is running or stopped.

Evaporation is sped up far beyond the real thing, about 2 m an hour, so thin films of
water dry up while you watch.

Water deeper than 1 m is drawn as a see-through surface; thinner water is not drawn.
At the shore the surface stays flat and runs into the bank, so the shoreline is where
the water meets the ground.

**How it works.** The water is a second height map: the depth of water on every sample.
Its surface is the ground plus the water, drawn as a see-through copy of the terrain
mesh. The water moves by the "virtual pipes" model: imagine a pipe from every sample to
each of its four neighbours, each remembering how fast water flows through it. Every
step, the difference in water surface height speeds the flow up or slows it down, so
water builds up speed down a river the way real water does. This runs in a compute
shader, `shaders/rain.glsl`, with one thread for each of the 6 million samples, in two passes:
first each sample updates the flow in its four pipes, then each sample adds up what
flows in and out.

## If it runs slowly

The full canyon needs a reasonably good graphics card. On a slower laptop, fly over one
of the two regions from Project 12 instead. Open `scripts/main.gd` and move the `#` so that a
region is the file that loads:

```gdscript
# const DEM_FILE := "res://dem/gc_dem.bin"
const DEM_FILE := "res://dem/gc_dem_region1.bin"
```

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
| How deep the rain starts | `scripts/main.gd` | `RAIN_METRES` |
| How long one step is, in simulated seconds | `scripts/main.gd` | `TIME_STEP` |
| How quickly the flow slows down | `scripts/main.gd` | `FRICTION` |
| How deep water must be to show as a surface | `scripts/main.gd` | `SURFACE_METRES` |
| How fast water evaporates | `scripts/main.gd` | `EVAPORATION_METRES_PER_HOUR` |
| The colour of the water | `shaders/water.gdshader` | `ALBEDO` |

One Godot unit is one sample of the data, which is 30 m on the ground. East is +X,
south is +Z and up is +Y.

## What is in the repository

| File | What it is |
|---|---|
| `project.godot` | The Godot project file: open this one |
| `scenes/main.tscn` | The scene Godot runs; it holds `scripts/main.gd` |
| `scripts/main.gd` | Loads the heights, builds the mesh in tiles, runs the rain, makes the minimap picture, the clock and the controls panel |
| `scripts/plane.gd` | The flying camera, the speed, altitude and heading panel, and the minimap |
| `shaders/terrain.gdshader` | Colours the rock by height and steepness, on the graphics card |
| `shaders/rain.glsl` | The compute shader that moves the water one step |
| `shaders/water.gdshader` | Draws the water surface |
| `dem/*.bin` | The heights, in a plain binary form that Godot can read |
| `dem/*.tiff` | The same heights as the TIFF files from the course |
| `tools/convert_dem.py` | The Python script that made the `.bin` files from the TIFFs |
| `notes.md` | The prep notes and what was built in class |

You do not need Python to run the flythrough; the `.bin` files are already here.
