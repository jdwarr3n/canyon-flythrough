# Erosion notes

How the erosion simulation on the `erosion` branch was designed, and why it ended up
the way it did. It was built on 2026-12-05, two days after the class demo, by trying
things, looking at them, and changing the rules that did not work.

## The short version

The simulation starts with the Grand Canyon filled back in, as a plateau with a river
running across it. The river's water is simulated on the graphics card, and the flowing
water cuts the ground. A notch forms where the river leaves the map, a gorge works its
way upstream from it, and the walls fall back in steps of cliff and slope. You can
switch rain on and off, and the runoff cuts side canyons.

**It is built to look right, not to predict.** The water moves as real water does, in
half-second steps. Everything about the cutting is invented or tuned by eye: how fast
it is, the clock that calls each step 100 years, the size of the river, the rain, and
the plateau it starts from. Where a measurement was available it was used, and those
places are marked below.

## The pieces

| Piece | What it is | Where |
|---|---|---|
| The plateau | The starting ground: the canyon filled in | `tools/make_plateau.py`, `dem/gc_plateau.bin` |
| The river's course | Where water lies at the start | `tools/make_plateau.py`, `dem/gc_river.bin` |
| The water | Depth of water on every sample, moved by the virtual pipes model | `shaders/rain.glsl`, passes 0 and 1 |
| The cutting | The ground lowered under flowing water, and walls that fall back | `shaders/rain.glsl`, pass 2 |
| The rock layers | Six layers with different strengths, estimated from the real canyon | `tools/fit_layers.py`, `dem/gc_layers.bin`; see [layer-notes.md](layer-notes.md) |
| The way out | The open west edge, where leaving water cuts the notch | `shaders/rain.glsl`, pass 1 |

The water model is the one from the class follow-up and is described in
[notes.md](notes.md), Phase 3. These notes cover what was added to it.

## The starting plateau

The plateau is invented. It is not the land as it was before the canyon.

- **A gentle slope,** from 2,000 m where the river enters (the south-east corner) to
  1,750 m where it leaves (the west edge).
- **A faint print of the real canyon,** at most 160 m deep. It is the real canyon's
  depth, scaled down and pressed into the slope. This is why the simulated river and
  its side streams follow the real courses: the simulation deepens the print, it does
  not find the course by itself.
- **Low bumps,** 12 m high and about 3 km across, so rain gathers into streams.
- **Every hollow filled level,** so water anywhere can reach the west edge.

The river is seeded: the simulation starts with water 8 m deep and three samples wide
along the whole course. Without that, the river took more than 50,000 steps to cross
the dry plateau before any cutting began, which read on the clock as five million
years of nothing.

## The river

The river is poured in near the south-east corner at 2,000 m³/s. The real Colorado
carries roughly 570 m³/s, so this is about three and a half times too big.

The flow does not set the river's width. At 20,000 m³/s the river was about a
kilometre wide, because the cutting planed the floor as wide as the water. At 2,000 it
cuts itself a slot one or two samples wide (30–60 m; the real river is about 90 m).
Raising the flow to 5,000 made the river deeper, up to 52 m, and no wider.

## How the water cuts

Each step, every sample of ground under water is lowered by:

    erodibility × rock hardness × (stream power − threshold)

- **Stream power** is how much water passes through the sample times how steeply the
  water surface slopes there. Depth counts only up to 10 m, so a deep, slow lake has
  little power.
- **The threshold** means a thin sheet of water on flat ground cuts nothing.
- **At most 3 cm is cut in one step.**

Three limits were added because the first versions went wrong without them:

| Rule | What it prevents |
|---|---|
| The ground is never cut lower than a small step above its lowest neighbour | Sloshing lakes dug pits up to 545 m deep. With the rule, a river bed always slopes toward the way out. |
| That step is 4.5 cm a sample: a slope of 1.5 m per km | Floods planed the lower canyon dead flat, and the river spread into a lake. 1.5 m per km is the real Colorado's gradient. |
| Nothing is cut below sea level | The canyon needs somewhere to stop. |

The second rule builds the real river's gradient in as a limit. So a simulated bed
that matches the real profile is partly something put in, not something found.

## The walls

Each rock layer has a steepest slope it can stand at. Ground steeper than that drops
by a quarter of the excess each step. So when the river cuts down, the walls above it
fall back until they stand at their angle again.

This rule sets an angle and nothing more. A wall that has reached its angle stops
moving unless the river cuts deeper. There is no slow retreat of cliffs over time, and
that is the model's biggest gap: see "What it gets wrong".

The rock that is cut or falls is removed. Nothing is carried downstream, laid down, or
piled up as scree.

## The rock layers

The first version used bands by height above sea level, with strengths that were
guesses. Its canyon had the wrong shape: gentle at the bottom and steepest in the
middle, close to the reverse of the real one.

The simulation now uses six layers estimated from the real canyon, described in
[layer-notes.md](layer-notes.md). The layers follow the real land, rising to the east.

| Layer | Steepest slope it stands at | Hardness |
|---|---|---|
| A, rim cap | 35° | fairly hard |
| B, upper cliff | 56° | hard |
| C, the bench | 35° | soft |
| D, main cliff | 58° | hard |
| E, ledge | 45° | in between |
| F, inner gorge | 65° | very hard |

The slopes are measured: they are the steep slopes found in the real canyon at each
layer's depth. The hardnesses are guesses.

With these layers the inner gorge came out right. Over the first 400 m above the
river, the simulated walls stand at 51–55°, against 53–57° in the real canyon.

The terrain's rock colours use the same six layers, so a change of colour on a wall is
a change of rock. The B key shows the plain layer colours of layer-viz instead.

One mismatch remains: the layers hang from the real canyon's rim surface, but the
simulation starts from the invented plateau, which is 400–700 m lower than the real
rim in the east. So the plateau there starts out in the deeper layers.

## The way out

This part changed the most.

1. **A notch cut in advance.** The first design cut a gap in the west edge down to
   492 m, the real river's height there, and fixed every edge sample for good. The
   gorge cut back from the notch. But the notch could not widen, so floods backed up
   behind it into a lake that drained like a spillway.
2. **A west edge that could fall back.** The walls beside the notch then widened, but
   the gap that water could leave through stayed 270 m wide.
3. **An open edge, cut by the water leaving.** This is the design that worked, and it
   was Joe's idea. The west edge is open: water reaching it anywhere flows off the map.
   Each step, an edge sample is lowered in proportion to the volume of water that left
   over it. There is no notch at the start. The river pours off the edge where the
   valley meets it, that stretch is cut down, and the notch forms there and sizes
   itself to the flow. The other three edges are walls.

The shader can measure how much water leaves, but not how steeply the land falls
beyond the map. That slope is assumed to be 1 in 2. In practice the notch deepens at
the 3 cm limit, and given enough time it reaches sea level.

## Rain

The V key switches rain on and off.

- **Rain on:** 0.25 mm of depth falls on every sample each step, and nothing dries.
- **Rain off:** still water dries at the same rate. So rain on flat ground is gone
  after as many dry steps as it fell.
- **Moving water never dries.** Water slower than 0.1 m/s dries at the full rate, and
  water faster than 0.3 m/s not at all. Without this the river dried up on the flat
  stretches.

The first design had wet periods on a timer. A manual switch suits how the simulation
is used: you watch, and choose when to disturb it. None of the rain numbers come from
physics.

What rain does: lakes fill in the flat places, the rivers run fat, and the runoff cuts
branching side canyons, each one cutting back from where it meets a deeper channel.
The branching appears without being put in, though the print of the real side streams
in the plateau helps decide where the branches start.

## The clock

The clock calls each step 100 years, so a million years is 10,000 steps. That is a
label. The water really moves in half-second steps, and a million years on the clock
is about an hour and a half of flow. The cutting rate was never tuned to make the
label true.

## What matched, and what did not

Measured against the real canyon, with the river at 2,000 m³/s and no rain:

| | Real | Simulated |
|---|---|---|
| River width | about 90 m | 30–60 m |
| River depth | about 12 m | 5–13 m |
| Inner gorge walls, first 400 m | 53–57° | 51–55° |
| Walls 400–800 m above the river | 4–16°, a broad bench | 43–46°, no bench |
| Canyon width at the rim | about 10 km | about 2 km |

The river figures are from a run before the layer model and the seeded river; the wall
slopes are from a run with both.

## What it gets wrong

- **No bench, and a canyon that is too narrow.** The real canyon is about 10 km wide
  because its cliffs have retreated for millions of years. The simulation has no rule
  for that. A rule that wears every slope back at a rate set by its rock was proposed
  and not built.
- **It cuts all the way to sea level.** The real canyon floor is at about 500 m here.
- **The cut rock vanishes.** There is no sediment and no scree. That was a decision,
  not an oversight.
- **Only the west edge is open.** Whether the cutting runs from west to east is set by
  that choice. Geologists still argue about how the real canyon formed; a step working
  upstream from the west is one published idea, not the agreed history.
- **The plateau and the river's course are put in by hand.**
- **Not measured since the last changes.** The open edge, the minimum slope and the
  rain were judged by eye. The table above predates them.

## Settings worth trying

| To change | File | Setting |
|---|---|---|
| How much water the river brings | `scripts/main.gd` | `RIVER_FLOW` |
| How hard it rains, and how fast still water dries | `scripts/main.gd` | `RAIN_MM_PER_STEP` |
| How fast water cuts, and the weakest flow that cuts | `scripts/main.gd` | `ERODIBILITY`, `CUT_THRESHOLD` |
| The most cut in one step | `scripts/main.gd` | `MOST_CUT_METRES` |
| How low the ground can be cut | `scripts/main.gd` | `BASE_LEVEL_METRES` |
| How thin water can be and still be drawn | `scripts/main.gd` | `SURFACE_METRES` |
| Each layer's hardness and steepest slope | `shaders/rain.glsl` | `rock_at` |
| The gentlest slope a river bed can be cut to | `shaders/rain.glsl` | `LEAST_SLOPE` |
| How steeply the land falls beyond the west edge | `shaders/rain.glsl` | `EDGE_SLOPE` |
| The shape of the starting plateau | `tools/make_plateau.py` | the constants at the top |

After changing `rain.glsl`, Godot recompiles it when the editor next opens the project.
After changing `make_plateau.py`, run it again with `python tools/make_plateau.py`.
