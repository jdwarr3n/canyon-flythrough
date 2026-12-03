# Canyon flythrough

Fly a plane over the Grand Canyon. The terrain is the elevation data from COMP 665
(Practice 5, Projects 12 and 13), drawn as a triangle mesh in the Godot game engine:
3000 × 2000 samples, about 12 million triangles. The rock is coloured in layers by
height, and the Colorado River, found from the data, runs along the bottom.

It was built live in the last class meeting of Fall 2026 by prompting Claude.
[notes.md](notes.md) has the prep notes (where the data comes from, the scale, the plan)
and an account of what was built in class.

## Run it

1. Install [Godot 4.7](https://godotengine.org/download) (the standard version, not .NET).
2. Download this repository: the green **Code** button on GitHub, then **Download ZIP**,
   and unzip it. Or clone it with git.
3. Start Godot, click **Import**, and pick the `project.godot` file in the folder.
4. Press **F5** to run.

You start in the canyon, 450 m above the river, looking downstream. The canyon appears
piece by piece over several seconds, nearest ground first. You can fly while it builds.

## Controls

| Key | What it does |
|---|---|
| W / S | Nose down / nose up |
| A / D | Roll left / right. Banking turns the plane. |
| Q / E | Rudder left / right |
| Up / Down arrow | Faster / slower |
| Space | Hold to level off |
| R | Back to the start |
| Esc | Quit |

The panel at the bottom shows your speed, your altitude above sea level and your compass
heading. The map in the lower right shows where you are; north is at the top.

There is no gravity and nothing stops you from flying through the ground.

## If it runs slowly

The full canyon needs a reasonably good graphics card. On a slower laptop, fly over one
of the two regions from Project 12 instead. Open `main.gd` and move the `#` so that a
region is the file that loads:

```gdscript
# const DEM_FILE := "res://dem/gc_dem.bin"
const DEM_FILE := "res://dem/gc_dem_region1.bin"
```

Each region is 500 × 500 samples: 15 km on a side and about half a million triangles.
A region has no river, and you start at its south edge, flying north.

## Things to change

All of these are constants near the top of a file.

| To change | File | Constant |
|---|---|---|
| Which terrain loads | `main.gd` | `DEM_FILE` |
| How much the heights are stretched (1.0 is real; 2.6 is the Week 12 plotly look) | `main.gd` | `EXAGGERATION` |
| The starting speed | `plane.gd` | `speed` |
| The top speed | `plane.gd` | `MAX_SPEED` |
| How quickly the plane pitches, rolls and turns | `plane.gd` | `PITCH_RATE`, `ROLL_RATE`, `BANK_TURN_RATE` |
| The rock colours and the heights where the layers change | `terrain.gdshader` | the `layer(...)` lines |
| The colour of the water | `water.gdshader` | `ALBEDO` |

One Godot unit is one sample of the data, which is 30 m on the ground. East is +X,
south is +Z and up is +Y.

## What is in the repository

| File | What it is |
|---|---|
| `main.gd` | Loads the heights, finds the river, builds the mesh in tiles, makes the minimap picture |
| `plane.gd` | The flying camera, the HUD and the minimap |
| `terrain.gdshader` | Colours the rock by height and steepness, on the graphics card |
| `water.gdshader` | Colours the river's surface |
| `dem/*.bin` | The heights, in a plain binary form that Godot can read |
| `dem/*.tiff` | The same heights as the TIFF files from the course |
| `tools/convert_dem.py` | The Python script that made the `.bin` files from the TIFFs |
| `notes.md` | The prep notes and what was built in class |

You do not need Python to run the flythrough; the `.bin` files are already here.
