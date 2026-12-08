extends Node3D
## Canyon flythrough: builds a landscape as a triangle mesh from elevation data, lets
## you fly over it, and runs water over it that cuts the ground.
##
## One Godot unit along the ground is one sample of the data.
## Column -> +X (east), row -> +Z (south), height -> +Y. North is -Z.
##
## Each example is a file of settings in examples/: its map and what happens on it.
## EXAMPLE names the one that runs. To run another without editing this file:
##     godot --path . -- --example=grand_canyon
const EXAMPLE := "mediterranean"

## The terrain is built in square tiles this many samples on a side, one tile per
## frame, so it appears piece by piece. 250 keeps a tile under 65,536 vertices.
const TILE := 250

## The settings an example file gives. Every one must be in the file, under the
## heading shown here; load_example reads them into these variables.
const SETTINGS := {
	"map": ["dem_file", "layers_file", "sample_metres", "file_step_metres", "file_datum_metres", "exaggeration"],
	"water": ["time_step", "ocean_cols", "west_edge_open", "river_source", "river_flow", "river_file",
		"rain_mm_per_step"],
	"erosion": ["erode", "erodibility", "cut_threshold", "most_cut_metres", "base_level_metres", "one_rock_slope"],
	"clock": ["clock_in_days", "years_per_step"],
	"camera": ["camera_target"],
}

# --- map ---
## The file of ground heights, in the layout tools/convert_dem.py writes.
var dem_file := ""
## The rock layers: six surfaces on a coarse grid, in the layout tools/fit_layers.py
## writes. Both the erosion and the layer colouring use them.
var layers_file := ""
## The distance on the ground from one sample to the next, in metres.
var sample_metres := 30.0
## A height in the file is a count of steps above a datum: metres above sea level are
## value x file_step_metres - file_datum_metres.
var file_step_metres := 0.1
var file_datum_metres := 0.0
## How much taller the ground is drawn than it is. 1.0 is true scale. Only the
## picture changes: the water and the erosion work in true metres.
var exaggeration := 1.0

# --- water ---
## Seconds of simulated time in one step. Waves cross a sample in about
## sqrt(sample_metres / 9.81) seconds, and a step must be well under that.
var time_step := 0.5
## The ocean: every sample in this many columns from the west edge that is below sea
## level holds water up to sea level, at the start and for good, however much runs
## out of it. 0 is no ocean.
var ocean_cols := 0
## True: water runs off the west edge of the map, and cuts a notch where it leaves.
## False: the west edge is a wall, like the other three.
var west_edge_open := true
## Where a river comes in (column, row), and how much water it brings, in cubic
## metres a second. 0 is no river.
var river_source := Vector2i.ZERO
var river_flow := 0.0
## A file of the river's course. The simulation starts with water lying along it,
## SEED_METRES deep, so the river is in place from the first step. With no file ("")
## the map starts dry but for the ocean.
var river_file := ""
## The rain, which X switches on and off. While it is on, this many millimetres of
## depth fall on every sample each step, and nothing dries. While it is off, still
## water dries up at the same rate, so what N steps of rain put on flat ground is gone
## after N dry steps. Moving water never dries (see rain.glsl). 0 is no rain and no
## drying.
var rain_mm_per_step := 0.0

# --- erosion ---
## True: the flowing water cuts the ground.
## False: the ground never changes, and the water is one fall of rain, RAIN_METRES deep.
var erode := true
## How fast flowing water cuts ordinary rock, the weakest flow that cuts at all, and
## the most that can be cut in one step, in metres.
var erodibility := 1.0
var cut_threshold := 0.00005
var most_cut_metres := 0.03
## The ground is never cut below this height, in metres above sea level.
var base_level_metres := 0.0
## Above 0: the rock is all one kind, as hard as ordinary rock, and this is the
## steepest slope it stands at, as rise over run; the layers then only colour the
## ground. 0: each layer has its own hardness and slope (rock_at in rain.glsl).
var one_rock_slope := 0.0

# --- clock ---
## True: the clock shows the water's own time, in days.
## False: it shows millions of years, calling each step years_per_step years. That is
## a label, not physics.
var clock_in_days := false
var years_per_step := 100.0

# --- camera ---
## The sample (column, row) the plane starts out looking at, from 100 samples to its west.
var camera_target := Vector2i.ZERO

var cols := 0
var rows := 0
var heights := PackedFloat32Array()  # in Godot units, row by row from the north edge
var lowest := INF    # the lowest and highest heights, in Godot units
var highest := -INF
var plane_start := Vector3.ZERO           # where the plane begins
var terrain_material := ShaderMaterial.new()   # the one material of every terrain tile
# The rock layers estimated from the real canyon: six surfaces on a coarse grid, as
# heights in Godot units, packed for two textures. Four surfaces go in the red, green,
# blue and alpha of one; two in the red and green of the other.
var layer_cols := 0
var layer_rows := 0
var layers_upper := PackedByteArray()
var layers_lower := PackedByteArray()
var raining := false                      # X switches the rain on and off
var layer_colouring := false              # C switches the terrain between rock colours and layer colours


func _ready() -> void:
	var start := Time.get_ticks_msec()
	load_example()
	load_heights(dem_file)
	load_layers()
	print("%d x %d samples loaded in %d ms" % [cols, rows, Time.get_ticks_msec() - start])
	RenderingServer.call_on_render_thread(setup_rain)
	add_light()
	add_camera()
	add_rain_hud()
	print("Ready to fly after %d ms" % (Time.get_ticks_msec() - start))
	await build_terrain()
	print("%d triangles, all built after %d ms" % [
		(cols - 1) * (rows - 1) * 2, Time.get_ticks_msec() - start])

	if "--shot" in OS.get_cmdline_user_args():
		save_screenshot()


## Reads the example's settings from its file in examples/. The example is EXAMPLE,
## or the name given on the command line as --example=name.
func load_example() -> void:
	var example := EXAMPLE
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--example="):
			example = argument.trim_prefix("--example=")
	var path := "res://examples/%s.cfg" % example
	var file := ConfigFile.new()
	assert(file.load(path) == OK, "cannot read " + path)
	for section in SETTINGS:
		for setting in SETTINGS[section]:
			assert(file.has_section_key(section, setting), "%s has no %s under [%s]" % [path, setting, section])
			var value: Variant = file.get_value(section, setting)
			assert(typeof(value) == typeof(get(setting)),
				"%s: %s should be written like %s" % [path, setting, var_to_str(get(setting))])
			set(setting, value)
	for section in file.get_sections():
		for setting in file.get_section_keys(section):
			assert(setting in SETTINGS.get(section, []), "%s: [%s] %s is not a setting" % [path, section, setting])
	print("example: ", example)


## Builds the terrain one tile per frame, nearest the plane first.
## Neighbouring tiles share their edge samples, so there are no gaps.
func build_terrain() -> void:
	# One material for every tile: the shader colours the rock by height and steepness.
	var material := terrain_material
	material.shader = preload("res://shaders/terrain.gdshader")
	material.set_shader_parameter("metres_per_unit", sample_metres / exaggeration)
	material.set_shader_parameter("ground", ground_texture)
	give_layers_to(material)
	# The water surface is the same mesh again, raised by the depth of the water.
	var water_material := ShaderMaterial.new()
	water_material.shader = preload("res://shaders/water.gdshader")
	water_material.set_shader_parameter("depth", water_texture)
	water_material.set_shader_parameter("ground", ground_texture)
	water_material.set_shader_parameter("surface_metres", SURFACE_METRES)
	water_material.set_shader_parameter("metres_per_unit", sample_metres / exaggeration)

	var corners: Array[Vector2i] = []
	for row0 in range(0, rows - 1, TILE):
		for col0 in range(0, cols - 1, TILE):
			corners.append(Vector2i(col0, row0))
	var plane_at := Vector2(plane_start.x, plane_start.z)
	corners.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return (Vector2(a) + Vector2(TILE, TILE) / 2.0).distance_squared_to(plane_at) \
			< (Vector2(b) + Vector2(TILE, TILE) / 2.0).distance_squared_to(plane_at))

	for corner in corners:
		var tile := MeshInstance3D.new()
		tile.mesh = build_mesh(corner.x, corner.y,
			mini(TILE + 1, cols - corner.x), mini(TILE + 1, rows - corner.y))
		tile.material_override = material
		tile.extra_cull_margin = CULL_MARGIN
		add_child(tile)
		var water := MeshInstance3D.new()
		water.mesh = tile.mesh
		water.material_override = water_material
		water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		water.extra_cull_margin = CULL_MARGIN
		add_child(water)
		await get_tree().process_frame


## Reads the rock layers of layers_file. Both
## Reads the rock layers of layers_file. Both
## the erosion and the layer colouring use them.
func load_layers() -> void:
	var file := FileAccess.open(layers_file, FileAccess.READ)
	layer_cols = file.get_32()
	layer_rows = file.get_32()
	var count := file.get_32()
	assert(count == 6, "six layer surfaces are expected")
	var size := layer_cols * layer_rows
	var surfaces: Array[PackedFloat32Array] = []
	for n in count:
		surfaces.append(file.get_buffer(size * 4).to_float32_array())   # in metres
	var upper := PackedFloat32Array()
	var lower := PackedFloat32Array()
	upper.resize(size * 4)
	lower.resize(size * 2)
	for i in size:
		for n in 4:
			upper[i * 4 + n] = surfaces[n][i] / sample_metres * exaggeration
		lower[i * 2] = surfaces[4][i] / sample_metres * exaggeration
		lower[i * 2 + 1] = surfaces[5][i] / sample_metres * exaggeration
	layers_upper = upper.to_byte_array()
	layers_lower = lower.to_byte_array()


## Gives the terrain shader the rock layers, for its second colouring, and the colour
## of each layer: the same colours layer-viz uses.
func give_layers_to(material: ShaderMaterial) -> void:
	material.set_shader_parameter("layers_upper", ImageTexture.create_from_image(
		Image.create_from_data(layer_cols, layer_rows, false, Image.FORMAT_RGBAF, layers_upper)))
	material.set_shader_parameter("layers_lower", ImageTexture.create_from_image(
		Image.create_from_data(layer_cols, layer_rows, false, Image.FORMAT_RGF, layers_lower)))
	material.set_shader_parameter("map_size", Vector2(cols, rows))
	var colours := PackedColorArray()
	for layer in preload("res://scripts/layer_viz.gd").LAYERS:
		colours.append(layer[3])
	material.set_shader_parameter("layer_colours", colours)


func load_heights(path: String) -> void:
	var file := FileAccess.open(path, FileAccess.READ)
	cols = file.get_32()
	rows = file.get_32()
	var raw := file.get_buffer(cols * rows * 2)
	heights.resize(cols * rows)
	for i in cols * rows:
		var metres := raw.decode_u16(i * 2) * file_step_metres - file_datum_metres
		heights[i] = metres / sample_metres * exaggeration
		lowest = minf(lowest, heights[i])
		highest = maxf(highest, heights[i])


## The water: a second height map holding the depth of water on every sample. It lives
## on the graphics card, and rain.glsl moves the water downhill one step at a time.
## With erode on, the flowing water also cuts the ground, and the canyon forms.

## How deep the rain is at the start, everywhere at once, when erode is false.
const RAIN_METRES := 10.0
## The depth of the water laid along the river's course at the start, in metres, and
## how many samples either side of the course it covers.
const SEED_METRES := 8.0
const SEED_HALF_WIDTH := 1
## The meshes are drawn this far outside their first shape, in Godot units, because
## the ground sinks and the water rises after they are made.
const CULL_MARGIN := 300.0
## The fraction of the flow lost to friction each step, so waves die down.
const FRICTION := 0.005
## Water deeper than this is drawn as a surface; thinner water is not drawn at all.
const SURFACE_METRES := 0.2
## The speeds the Left and Right arrows step through, in steps per second.
const SPEEDS: Array[int] = [1, 2, 5, 10, 30, 60, 120, 300, 600, 1200, 3000]
## No more than this many steps in one frame, so the picture keeps moving.
const MOST_STEPS_PER_FRAME := 200

var rd: RenderingDevice
var ground_rd: RID
var water_rd: RID
var flow_rd: RID
var rain_shader: RID
var rain_pipeline: RID
var rain_uniforms: RID
var layers_upper_rd: RID   # the rock layers, for rain.glsl to read
var layers_lower_rd: RID
var layers_sampler: RID
var water_texture := Texture2DRD.new()   # the water depths, for water.gdshader to read
var ground_texture := Texture2DRD.new()  # the ground heights, for water.gdshader to read

var running := false   # the water starts stopped; Q starts and stops it
var rain_step := 0
var speed_index := 5
var step_clock := 0.0
var controls_panel := PanelContainer.new()   # the list of keys, top left; Tab hides and shows it
var clock_time := Label.new()    # the simulated time, large, in the panel bottom left
var clock_state := Label.new()   # running or paused, and the speed
var clock_step := Label.new()    # the step count


## Runs on the render thread: compiles rain.glsl and puts the ground and the water
## on the graphics card.
func setup_rain() -> void:
	rd = RenderingServer.get_rendering_device()
	var shader_file: RDShaderFile = load("res://shaders/rain.glsl")
	rain_shader = rd.shader_create_from_spirv(shader_file.get_spirv())
	rain_pipeline = rd.compute_pipeline_create(rain_shader)
	ground_rd = make_image(RenderingDevice.DATA_FORMAT_R32_SFLOAT, heights.to_byte_array())
	water_rd = make_image(RenderingDevice.DATA_FORMAT_R32_SFLOAT, first_water())
	flow_rd = make_image(RenderingDevice.DATA_FORMAT_R32G32B32A32_SFLOAT, PackedByteArray())
	var uniforms: Array[RDUniform] = []
	for rid in [ground_rd, water_rd, flow_rd]:
		var uniform := RDUniform.new()
		uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
		uniform.binding = uniforms.size()
		uniform.add_id(rid)
		uniforms.append(uniform)
	# The rock layers: two small textures the shader reads with smoothing between samples.
	var smooth := RDSamplerState.new()
	smooth.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	smooth.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	layers_sampler = rd.sampler_create(smooth)
	layers_upper_rd = make_layer_texture(RenderingDevice.DATA_FORMAT_R32G32B32A32_SFLOAT, layers_upper)
	layers_lower_rd = make_layer_texture(RenderingDevice.DATA_FORMAT_R32G32_SFLOAT, layers_lower)
	for rid in [layers_upper_rd, layers_lower_rd]:
		var uniform := RDUniform.new()
		uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
		uniform.binding = uniforms.size()
		uniform.add_id(layers_sampler)
		uniform.add_id(rid)
		uniforms.append(uniform)
	rain_uniforms = rd.uniform_set_create(uniforms, rain_shader, 0)
	rd.texture_clear(flow_rd, Color(0, 0, 0, 0), 0, 1, 0, 1)
	water_texture.set_deferred("texture_rd_rid", water_rd)
	ground_texture.set_deferred("texture_rd_rid", ground_rd)


## A texture on the graphics card holding rock layer surfaces, for the compute shader to read.
func make_layer_texture(format: int, data: PackedByteArray) -> RID:
	var texture_format := RDTextureFormat.new()
	texture_format.format = format
	texture_format.width = layer_cols
	texture_format.height = layer_rows
	texture_format.usage_bits = RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT \
		| RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
	return rd.texture_create(texture_format, RDTextureView.new(), [data])


## A texture on the graphics card that the compute shader can write and other shaders can read.
func make_image(format: int, data: PackedByteArray) -> RID:
	var texture_format := RDTextureFormat.new()
	texture_format.format = format
	texture_format.width = cols
	texture_format.height = rows
	texture_format.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT \
		| RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT \
		| RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT \
		| RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT 		| RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT
	var contents: Array[PackedByteArray] = []
	if not data.is_empty():
		contents.append(data)
	return rd.texture_create(texture_format, RDTextureView.new(), contents)


## The water at the start, in Godot units. With erode on: water along the river's
## course and none anywhere else. Without: the same depth of rain on every sample.
func first_water() -> PackedByteArray:
	var depths := PackedFloat32Array()
	depths.resize(cols * rows)
	if not erode:
		depths.fill(RAIN_METRES / sample_metres * exaggeration)
		return depths.to_byte_array()
	# The ocean starts full.
	for row in rows:
		for col in mini(ocean_cols, cols):
			depths[row * cols + col] = maxf(0.0, -heights[row * cols + col])
	if river_file.is_empty():
		return depths.to_byte_array()
	var file := FileAccess.open(river_file, FileAccess.READ)
	for n in file.get_32():
		var col := file.get_16()
		var row := file.get_16()
		for r in range(maxi(row - SEED_HALF_WIDTH, 1), mini(row + SEED_HALF_WIDTH, rows - 2) + 1):
			for c in range(maxi(col - SEED_HALF_WIDTH, 1), mini(col + SEED_HALF_WIDTH, cols - 2) + 1):
				depths[r * cols + c] = SEED_METRES / sample_metres * exaggeration
	return depths.to_byte_array()


## Runs on the render thread: moves the water the given number of steps, with rain
## falling or not. With erode on, each step also cuts the ground.
func run_rain_steps(count: int, rain_falls: bool) -> void:
	var units := exaggeration / sample_metres   # Godot units of height in a metre
	var params := PackedByteArray()
	params.resize(80)
	params.encode_s32(0, cols)
	params.encode_s32(4, rows)
	params.encode_float(12, time_step)
	params.encode_float(16, 9.81 / sample_metres)   # gravity, in Godot units a second squared
	params.encode_float(20, FRICTION)
	# It either rains or dries, never both.
	var rain := rain_mm_per_step / 1000.0 * units
	params.encode_float(24, 0.0 if rain_falls else rain)
	params.encode_float(28, rain if rain_falls else 0.0)
	params.encode_s32(32, river_source.x)
	params.encode_s32(36, river_source.y)
	if erode:
		# The river's water is spread over the 21 samples within 2.5 of the source.
		params.encode_float(40, river_flow * time_step / (sample_metres * sample_metres) / 21.0 * units)
		params.encode_float(44, erodibility)
	params.encode_float(48, cut_threshold)
	params.encode_float(52, most_cut_metres * units)
	# Water runs off the west edge of the map, and off any other edge sample down at
	# the base level. Without erode that is every edge sample, as the base level is
	# then above all the ground.
	params.encode_float(56, base_level_metres * units + 0.001 if erode else 1e9)
	params.encode_float(60, sample_metres / exaggeration)
	params.encode_float(64, sample_metres)
	params.encode_float(68, one_rock_slope)
	params.encode_s32(72, ocean_cols)
	params.encode_s32(76, 1 if west_edge_open else 0)
	var passes := 3 if erode else 2
	var list := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(list, rain_pipeline)
	rd.compute_list_bind_uniform_set(list, rain_uniforms, 0)
	for n in count:
		for pass_number in passes:
			params.encode_s32(8, pass_number)
			rd.compute_list_set_push_constant(list, params, params.size())
			rd.compute_list_dispatch(list, ceili(cols / 8.0), ceili(rows / 8.0), 1)
			rd.compute_list_add_barrier(list)
	rd.compute_list_end()


## Frees what setup_rain put on the graphics card, when the program closes.
func _exit_tree() -> void:
	water_texture.texture_rd_rid = RID()
	ground_texture.texture_rd_rid = RID()
	RenderingServer.call_on_render_thread(free_rain)


func free_rain() -> void:
	for rid in [rain_uniforms, rain_pipeline, ground_rd, water_rd, flow_rd,
			layers_upper_rd, layers_lower_rd, layers_sampler, rain_shader]:
		if rid.is_valid():
			rd.free_rid(rid)


## Runs on the render thread: puts back the ground and the water as they were at the start.
func reset_rain() -> void:
	rd.texture_update(ground_rd, 0, heights.to_byte_array())
	rd.texture_update(water_rd, 0, first_water())
	rd.texture_clear(flow_rd, Color(0, 0, 0, 0), 0, 1, 0, 1)


## Q starts and stops the water. E puts everything back and stops, as at the start.
## X switches the rain on and off. C switches the ground's colouring.
## The Left and Right arrows make the simulation slower and faster.
## Tab hides and shows the panel of controls.
func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	match event.physical_keycode:
		KEY_Q:
			running = not running
		KEY_E:
			running = false
			raining = false
			RenderingServer.call_on_render_thread(reset_rain)
			rain_step = 0
			step_clock = 0.0
		KEY_TAB:
			controls_panel.visible = not controls_panel.visible
		KEY_X:
			raining = erode and not raining
		KEY_C:
			layer_colouring = not layer_colouring
			terrain_material.set_shader_parameter("show_layers", layer_colouring)
		KEY_LEFT:
			speed_index = maxi(speed_index - 1, 0)
		KEY_RIGHT:
			speed_index = mini(speed_index + 1, SPEEDS.size() - 1)


func _process(delta: float) -> void:
	if running:
		step_clock += delta * SPEEDS[speed_index]
		var count := mini(floori(step_clock), MOST_STEPS_PER_FRAME)
		step_clock -= floorf(step_clock)
		if count > 0 and rain_uniforms.is_valid():
			RenderingServer.call_on_render_thread(run_rain_steps.bind(count, raining))
			rain_step += count
	update_clock()


## The controls panel in the top left, and the clock panel in the bottom left showing
## how far the simulation has run.
func add_rain_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	add_controls_panel(layer)

	var panel := PanelContainer.new()
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0, 0, 0, 0.6)
	box.set_corner_radius_all(10)
	box.set_content_margin_all(14)
	panel.add_theme_stylebox_override("panel", box)
	layer.add_child(panel)
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = 300
	panel.add_child(column)
	var caption := Label.new()
	caption.text = "SIMULATED HOURS"
	if erode:
		caption.text = "SIMULATED DAYS" if clock_in_days else "MILLIONS OF YEARS"
	for label in [caption, clock_time, clock_state, clock_step]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		column.add_child(label)
	caption.add_theme_font_size_override("font_size", 22)
	caption.add_theme_color_override("font_color", Color(0.6, 0.85, 1.0))
	clock_time.add_theme_font_size_override("font_size", 56)
	clock_state.add_theme_font_size_override("font_size", 22)
	clock_step.add_theme_font_size_override("font_size", 22)
	clock_step.add_theme_color_override("font_color", Color(0.75, 0.75, 0.75))
	panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 24)
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	update_clock()


## A small panel listing every key, in two groups: flying and water. Tab hides and
## shows it.
func add_controls_panel(layer: CanvasLayer) -> void:
	var panel := controls_panel
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0, 0, 0, 0.6)
	box.set_corner_radius_all(10)
	box.set_content_margin_all(12)
	panel.add_theme_stylebox_override("panel", box)
	panel.position = Vector2(24, 24)
	layer.add_child(panel)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 2)
	panel.add_child(grid)
	var rows := [
		["FLYING", ""],
		["W / S", "nose down / up"],
		["A / D", "roll left / right, to turn"],
		["Up / Down", "faster / slower"],
		["Space", "level off"],
		["R", "back to the start"],
		["", ""],
		["EROSION" if erode else "WATER", ""],
		["Q", "start / stop"],
		["E", "reset"],
		["X", "rain on / off"],
		["C", "rock colours / layer colours"],
		["Left / Right", "slower / faster"],
		["", ""],
		["Tab", "hide / show this panel"],
		["Esc", "quit"],
	]
	for row in rows:
		var key := Label.new()
		var action := Label.new()
		key.text = row[0]
		action.text = row[1]
		key.add_theme_font_size_override("font_size", 18)
		action.add_theme_font_size_override("font_size", 18)
		if row[1] == "" and row[0] != "":
			key.add_theme_color_override("font_color", Color(0.6, 0.85, 1.0))   # a heading
		else:
			key.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))   # a key
		grid.add_child(key)
		grid.add_child(action)


## The clock: the time, whether the simulation is running and how fast, and the step
## count. With erode on the time is in millions of years, and the last line says
## whether it is a wet period; without, the time is the water's own, in hours.
func update_clock() -> void:
	var speed := SPEEDS[speed_index]
	var state := "RUNNING" if running else "STOPPED"
	if erode:
		if clock_in_days:
			clock_time.text = "%.1f d" % (rain_step * time_step / 86400.0)
		else:
			clock_time.text = "%.2f Myr" % (rain_step * years_per_step / 1e6)
		clock_state.text = "%s   %d steps/s" % [state, speed]
		clock_step.text = "%s   step %s" % [
			"RAINING" if raining else "dry", format_thousands(rain_step)]
		clock_step.add_theme_color_override("font_color",
			Color(0.6, 0.85, 1.0) if raining else Color(0.75, 0.75, 0.75))
	else:
		clock_time.text = "%.1f h" % (rain_step * time_step / 3600.0)
		clock_state.text = "%s   %d steps/s  (%dx real time)" % [
			state, speed, roundi(speed * time_step)]
		clock_step.text = "step %s" % format_thousands(rain_step)
	clock_state.add_theme_color_override("font_color",
		Color(0.5, 1.0, 0.5) if running else Color(1.0, 0.8, 0.3))


func format_thousands(n: int) -> String:
	var digits := str(n)
	var out := ""
	for i in digits.length():
		if i > 0 and (digits.length() - i) % 3 == 0:
			out += ","
		out += digits[i]
	return out


func height_at(col: int, row: int) -> float:
	return heights[clampi(row, 0, rows - 1) * cols + clampi(col, 0, cols - 1)]


## Builds the mesh for a block of samples: w columns and h rows, starting at (col0, row0).
func build_mesh(col0: int, row0: int, w: int, h: int) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	vertices.resize(w * h)
	normals.resize(w * h)
	indices.resize((w - 1) * (h - 1) * 6)

	# One vertex per sample. The normal comes from the slope to the four neighbours.
	var v := 0
	for row in range(row0, row0 + h):
		for col in range(col0, col0 + w):
			vertices[v] = Vector3(col, height_at(col, row), row)
			normals[v] = Vector3(
				height_at(col - 1, row) - height_at(col + 1, row),
				2.0,
				height_at(col, row - 1) - height_at(col, row + 1)).normalized()
			v += 1

	# Two triangles per square of four neighbouring samples.
	var i := 0
	for r in h - 1:
		for c in w - 1:
			var a := r * w + c  # north-west corner
			var b := a + 1      # north-east
			var d := a + w      # south-west
			var e := d + 1      # south-east
			indices[i] = a
			indices[i + 1] = b
			indices[i + 2] = e
			indices[i + 3] = a
			indices[i + 4] = e
			indices[i + 5] = d
			i += 6

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func add_light() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, -60, 0)
	add_child(sun)

	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.55, 0.7, 0.9)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(1, 1, 1)
	environment.ambient_light_energy = 0.3
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)


## The plane starts 100 samples west of camera_target and 1,200 m above the ground
## there, looking down at that spot. It starts at rest: Up arrow to move.
func add_camera() -> void:
	var plane := Camera3D.new()
	plane.set_script(preload("res://scripts/plane.gd"))
	var edge_height := height_at(camera_target.x, camera_target.y)
	plane.position = Vector3(camera_target.x - 100.0, edge_height + 1200.0 / sample_metres * exaggeration, camera_target.y)
	var looking_at := Vector3(camera_target.x, edge_height - 300.0 / sample_metres * exaggeration, camera_target.y)
	plane.basis = Basis.looking_at(looking_at - plane.position, Vector3.UP)
	plane.speed = 0.0
	plane_start = plane.position
	plane.metres_per_unit_up = sample_metres / exaggeration
	plane.metres_per_unit_along = sample_metres
	plane.minimap_texture = ground_texture
	plane.minimap_material = make_minimap_material()
	plane.map_size = Vector2(cols, rows)
	add_child(plane)


## The minimap shows the ground heights straight from the graphics card, so it
## changes as the ground is cut. minimap.gdshader turns a height into a colour:
## low ground dark brown, high ground red, and water blue over it.
## The lowest colour is the base level when erode is on, as the ground can sink to it.
func make_minimap_material() -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/minimap.gdshader")
	var floor_height := lowest
	if erode:
		floor_height = minf(lowest, base_level_metres / sample_metres * exaggeration)
	material.set_shader_parameter("lowest", floor_height)
	material.set_shader_parameter("highest", highest)
	material.set_shader_parameter("water", water_texture)
	material.set_shader_parameter("water_shows", SURFACE_METRES / sample_metres * exaggeration)
	return material


## Runs on the render thread: prints the ground now, the ground at the start and the
## water depth, in metres, along the row of camera_target for 12 samples either side of it.
## With --probe as well as --shot.
func probe() -> void:
	var ground := rd.texture_get_data(ground_rd, 0).to_float32_array()
	var water := rd.texture_get_data(water_rd, 0).to_float32_array()
	var metres := sample_metres / exaggeration
	var most_cut := 0.0
	var cut_samples := 0
	for i in cols * rows:
		var cut := (heights[i] - ground[i]) * metres
		if cut > 0.01:
			cut_samples += 1
		most_cut = maxf(most_cut, cut)
	print("step %d: %d samples cut more than 1 cm, the most by %.2f m" % [rain_step, cut_samples, most_cut])
	for col in range(camera_target.x - 12, camera_target.x + 13):
		var i := camera_target.y * cols + col
		print("col %d: ground %.1f m (was %.1f), water %.1f m deep" % [
			col, ground[i] * metres, heights[i] * metres, water[i] * metres])


## For checking the picture from the command line: godot --path . -- --shot
## With --steps=20000 as well, it runs that many steps first.
func save_screenshot() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--steps="):
			var wanted := int(argument.trim_prefix("--steps="))
			while rain_step < wanted:
				var count := mini(200, wanted - rain_step)
				RenderingServer.call_on_render_thread(run_rain_steps.bind(count, raining))
				rain_step += count
				await get_tree().process_frame
	if "--probe" in OS.get_cmdline_user_args():
		RenderingServer.call_on_render_thread(probe)
	for n in 10:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://shot.png")
	print("Saved ", ProjectSettings.globalize_path("user://shot.png"))
	get_tree().quit()
