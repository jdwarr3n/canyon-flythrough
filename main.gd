extends Node3D
## Canyon flythrough: builds the Grand Canyon as a triangle mesh from elevation data.
##
## One Godot unit is one sample of the data: 30 m on the ground.
## Column -> +X (east), row -> +Z (south), height -> +Y. North is -Z.

## Which file to load. The regions are 500 x 500; the full canyon is 3000 x 2000.
## On a slow laptop, use a region.
const DEM_FILE := "res://dem/gc_dem.bin"
# const DEM_FILE := "res://dem/gc_dem_region1.bin"
# const DEM_FILE := "res://dem/gc_dem_region2.bin"
# const DEM_FILE := "res://dem/ridge.bin"

## The terrain is built in square tiles this many samples on a side, one tile per
## frame, so it appears piece by piece. 250 keeps a tile under 65,536 vertices.
const TILE := 250

## Heights in the file are decimetres and a sample is 30 m, so value / 300 is true scale.
const HEIGHT_SCALE := 1.0 / 300.0
## 1.0 is the real canyon. 2.6 is the look of the Week 12 plotly page.
const EXAGGERATION := 1.0

var cols := 0
var rows := 0
var heights := PackedFloat32Array()  # in Godot units, row by row from the north edge
var lowest := INF    # the lowest and highest heights, in Godot units
var highest := -INF


func _ready() -> void:
	var start := Time.get_ticks_msec()
	load_heights(DEM_FILE)
	print("%d x %d samples loaded in %d ms" % [cols, rows, Time.get_ticks_msec() - start])
	add_light()
	add_camera()
	print("Ready to fly after %d ms" % (Time.get_ticks_msec() - start))

	await build_terrain()
	print("%d triangles, all built after %d ms" % [
		(cols - 1) * (rows - 1) * 2, Time.get_ticks_msec() - start])

	if "--shot" in OS.get_cmdline_user_args():
		save_screenshot()


## Builds the terrain one tile per frame, nearest the plane first.
## Neighbouring tiles share their edge samples, so there are no gaps.
func build_terrain() -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.8, 0.7, 0.6)

	var corners: Array[Vector2i] = []
	for row0 in range(0, rows - 1, TILE):
		for col0 in range(0, cols - 1, TILE):
			corners.append(Vector2i(col0, row0))
	var plane_at := Vector2(cols / 2.0, rows)
	corners.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return (Vector2(a) + Vector2(TILE, TILE) / 2.0).distance_squared_to(plane_at) \
			< (Vector2(b) + Vector2(TILE, TILE) / 2.0).distance_squared_to(plane_at))

	for corner in corners:
		var tile := MeshInstance3D.new()
		tile.mesh = build_mesh(corner.x, corner.y,
			mini(TILE + 1, cols - corner.x), mini(TILE + 1, rows - corner.y))
		tile.material_override = material
		add_child(tile)
		await get_tree().process_frame


func load_heights(path: String) -> void:
	var file := FileAccess.open(path, FileAccess.READ)
	cols = file.get_32()
	rows = file.get_32()
	var raw := file.get_buffer(cols * rows * 2)
	heights.resize(cols * rows)
	for i in cols * rows:
		heights[i] = raw.decode_u16(i * 2) * HEIGHT_SCALE * EXAGGERATION
		lowest = minf(lowest, heights[i])
		highest = maxf(highest, heights[i])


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


## The plane starts at the middle of the south edge, above the highest ground,
## flying north with its nose a little down.
func add_camera() -> void:
	var plane := Camera3D.new()
	plane.set_script(preload("res://plane.gd"))
	plane.position = Vector3(cols / 2.0, highest + 30.0 * EXAGGERATION, rows)
	plane.rotation_degrees.x = -12.0
	plane.metres_per_unit_up = 30.0 / EXAGGERATION
	plane.minimap_texture = make_minimap_picture()
	plane.map_size = Vector2(cols, rows)
	add_child(plane)


## The elevation picture for the minimap: low ground blue, high ground red,
## like the RdBu_r colormap of the Week 5 notebook. Large terrains are sampled
## every few points so the picture stays about 400 pixels wide.
func make_minimap_picture() -> ImageTexture:
	var colours := Gradient.new()
	colours.offsets = PackedFloat32Array([0.0, 0.25, 0.5, 0.75, 1.0])
	colours.colors = PackedColorArray([
		Color(0.02, 0.19, 0.38), Color(0.40, 0.66, 0.81), Color(0.97, 0.97, 0.97),
		Color(0.84, 0.38, 0.30), Color(0.40, 0.00, 0.12)])
	var step := ceili(cols / 400.0)
	var image := Image.create(cols / step, rows / step, false, Image.FORMAT_RGB8)
	for y in image.get_height():
		for x in image.get_width():
			var h := heights[y * step * cols + x * step]
			image.set_pixel(x, y, colours.sample((h - lowest) / (highest - lowest)))
	return ImageTexture.create_from_image(image)


## For checking the picture from the command line: godot --path . -- --shot
func save_screenshot() -> void:
	for n in 10:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://shot.png")
	print("Saved ", ProjectSettings.globalize_path("user://shot.png"))
	get_tree().quit()
