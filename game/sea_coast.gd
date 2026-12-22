class_name SeaCoast
extends RefCounted
## A small texture of "metres out from the shore" along the coast where the land meets the
## sea past the end of the road, for the water shader's shallows and breaking foam lines.
## (The town's own shore is worked out in the shader from Town.shore(), since the town moves.)
##
## Distance is estimated as water depth / slope of the sea bed, which is smooth and cheap:
## no distance transform needed.

const MAX_DIST := 60.0 ## Metres; stored as 0..1 of this.

var texture: ImageTexture
var rect := Rect2() ## World x, z covered.

var _land: Land
var _nx := 0
var _nz := 0
var _h := PackedFloat32Array()
var _rows: Array = []


func build(land: Land, tree: SceneTree, progress: Callable) -> void:
	_land = land
	var end := land.course.points[land.course.last_index()]
	rect = Rect2(end.x - 7000.0, end.z - 700.0, 14000.0, 1300.0)
	_nx = 1024
	_nz = 112
	_rows.resize(_nz)
	await Parallel.run(tree, _nz, _row, "Shaping the shore", progress)
	for r in _rows:
		_h.append_array(r)
	_rows.clear()
	var img := Image.create(_nx, _nz, false, Image.FORMAT_L8)
	var cx := rect.size.x / float(_nx - 1)
	var cz := rect.size.y / float(_nz - 1)
	for j in _nz:
		for i in _nx:
			var h := _h[j * _nx + i]
			var d := 0.0
			if h < 0.0:
				var gx := (_h[j * _nx + mini(i + 1, _nx - 1)] - _h[j * _nx + maxi(i - 1, 0)]) / (2.0 * cx)
				var gz := (_h[mini(j + 1, _nz - 1) * _nx + i] - _h[maxi(j - 1, 0) * _nx + i]) / (2.0 * cz)
				d = -h / maxf(Vector2(gx, gz).length(), 0.06)
			img.set_pixel(i, j, Color(clampf(d / MAX_DIST, 0.0, 1.0), 0, 0))
	texture = ImageTexture.create_from_image(img)
	_h = PackedFloat32Array()


func _row(j: int) -> void:
	var z := rect.position.y + rect.size.y * float(j) / float(_nz - 1)
	var land := _land.thread_copy()
	var r := land.row(z)
	var line := PackedFloat32Array()
	line.resize(_nx)
	for i in _nx:
		var x := rect.position.x + rect.size.x * float(i) / float(_nx - 1)
		line[i] = land.height_in_row(x, r)
	_rows[j] = line # each job writes only its own slot
