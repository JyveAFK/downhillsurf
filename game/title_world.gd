class_name TitleWorld
extends Node3D
## The title screen's backdrop: the rider rolling very slowly along a ridge road high above
## the bay, trees drifting past, while the camera slowly circles them. Its own small scene
## (no seeded mountain), so it is up in a moment.
##
## The road is a treadmill: the rider stays put and the ground, road and trees slide back
## and wrap every `TILE` metres (everything on them repeats with that period, so the wrap
## never shows). The sea, distant hills and clouds stay still, far away.
##
## It uses the same sky, light, time of day (`set_time`), path style (`set_path`), rider and
## board (Main's PropSet) as the ride.

const TILE := 120.0 ## Metres; a multiple of the road's 12 m dashes.
const TILES := 20 ## How many tiles long the ridge is (centred on the rider).

## Rolling speed, m/s (about 7 km/h).
@export var roll_speed := 2.0
## Seconds for one slow circle round the rider.
@export var orbit_seconds := 70.0
## Start the circle this far round (radians).
@export var start_yaw := 0.6
@export var orbit_distance := 4.6
@export var orbit_height := 0.55
## Where the rider sits across the screen (0..1), leaving room for the menu.
@export var screen_x := 0.7

var _scroll: Node3D
var _camera: Camera3D
var _daylight: Daylight
var _clouds: Clouds
var _model: RiderModel
var _board: Node3D
var _road_mat: ShaderMaterial
var _noise_tex: NoiseTexture2D
var _shift := 0.0
var _yaw := 0.0
var _t := 0.0


func _ready() -> void:
	var main_scene := load("res://game/main.tscn") as PackedScene
	var env: Environment = _main_property(main_scene, "WorldEnvironment", "environment")
	env = env.duplicate(true) if env != null else Environment.new()
	var props := PropModels.apply(_main_property(main_scene, "Main", "props") as PropSet)
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.2
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 60.0
	add_child(sun)

	_noise_tex = NoiseTexture2D.new()
	_noise_tex.width = 256
	_noise_tex.height = 256
	_noise_tex.seamless = true
	_noise_tex.generate_mipmaps = true
	var n := FastNoiseLite.new()
	n.frequency = 0.012
	n.fractal_octaves = 4
	_noise_tex.noise = n
	var toon := _mat("res://shaders/toon.gdshader")
	var foliage := _mat("res://shaders/foliage.gdshader")
	foliage.set_shader_parameter("sway", 0.012)
	foliage.set_shader_parameter("sway_height", 1.0)
	var rock_mat := _mat("res://shaders/toon.gdshader")
	rock_mat.set_shader_parameter("albedo", Color(1.0, 0.93, 0.82))
	_road_mat = _mat("res://shaders/road.gdshader")
	var water := _mat("res://shaders/water.gdshader")
	var cloud_mat := _mat("res://shaders/cloud.gdshader")
	cloud_mat.set_shader_parameter("base_height", 0.0)
	cloud_mat.set_shader_parameter("cloud_height", 0.7)

	_scroll = Node3D.new()
	_scroll.name = "Treadmill"
	add_child(_scroll)
	_build_ground(toon)
	_build_road()
	_build_trees(foliage, rock_mat)

	# Far below and far away: the sea, some hills across the bay, and the clouds.
	var sea := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(60000, 60000)
	sea.mesh = plane
	sea.material_override = water
	sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sea.position = Vector3(0, -420.0, 0)
	add_child(sea)
	_build_far_hills(toon)
	var clouds := Clouds.new()
	clouds.material = cloud_mat
	add_child(clouds)
	clouds.build(7, Vector3.ZERO, Vector3(1, 0, 0), -300.0)

	# The rider and board, as in the ride.
	var board_scene: PackedScene = props.board if props != null and props.board != null else load("res://game/board.tscn")
	_board = board_scene.instantiate()
	if not _board is Board:
		var holder := Board.new()
		holder.add_child(_board)
		_board = holder
	add_child(_board)
	var rider_scene: PackedScene = props.rider_model if props != null and props.rider_model != null else load("res://game/rider_model.tscn")
	var m := rider_scene.instantiate()
	if m is RiderModel:
		_model = m
	else:
		_model = RiderModel.new()
		_model.add_child(m)
	_model.position = Vector3(0, Rider.DECK_HEIGHT, 0)
	var blob := BlobShadow.create(Vector2(1.0, 1.7))
	blob.position = Vector3(0, 0.02, 0.05)
	add_child(blob)
	add_child(_model)
	# The ride's off-road spray, drawn here out of sight under the road so its shader is
	# compiled before the ride (no hitch the first time you run onto the grass).
	var warm := OffroadSpray.new()
	warm.position = Vector3(0, -0.8, 0.3)
	add_child(warm)
	warm.set_strength(0.5)

	_camera = Camera3D.new()
	_camera.fov = 52.0
	_camera.near = 0.1
	_camera.far = 30000.0
	add_child(_camera)
	_camera.current = true
	_yaw = start_yaw
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--title-yaw="):
			_yaw = deg_to_rad(float(arg.get_slice("=", 1)))

	_daylight = Daylight.new()
	_daylight.sun = sun
	_daylight.env = env
	_daylight.sky = env.sky.sky_material as ShaderMaterial if env.sky != null else null
	_daylight.clouds = cloud_mat
	_daylight.water = water
	_clouds = clouds
	Quality.changed.connect(_on_quality_changed)
	_on_quality_changed()
	set_time(GameSettings.time_of_day)
	set_path(GameSettings.path_width)
	RenderingServer.global_shader_parameter_set("tunnel_dark", 0.0)


func _on_quality_changed() -> void:
	Quality.apply_light(_daylight.sun, _daylight.env)
	_clouds.set_share(Quality.clouds())


## Follow the time of day picked on the menu.
func set_time(t: int) -> void:
	_daylight.time = t
	_daylight._last_mix = -1.0
	_daylight.update(0.55) # the Sunset ride shows its golden middle


## Follow the path picked on the menu (the road's look; its width stays the same).
func set_path(p: int) -> void:
	_road_mat.set_shader_parameter("centre_line", 1.0 if p == 2 else 0.0)
	_road_mat.set_shader_parameter("edge_lines", 0.0 if p == 0 else 1.0)
	_road_mat.set_shader_parameter("gravel", 1.0 if p == 0 else 0.0)


func _process(delta: float) -> void:
	_t += delta
	if _t > 2.0: # (once its shaders are made)
		Quality.watch(false)
	# Roll: the world slides back under the rider and wraps a tile at a time.
	_shift = fmod(_shift + roll_speed * delta, TILE)
	_scroll.position.z = _shift
	_board.set("speed", roll_speed)
	var sway := sin(_t * 0.45) * 0.08 + sin(_t * 0.17) * 0.05
	_board.set("lean", sway)
	_model.speed = roll_speed
	_model.lean = sway / 0.78
	var level := Transform3D(Basis.IDENTITY, _model.position)
	_model.deck = level.affine_inverse() * (_board as Board).deck_shift() * level
	RenderingServer.global_shader_parameter_set("rider_wind", Vector4(0, 0, 1, 0.12))
	# The camera circles slowly round the rider's head, with the rider set to the right.
	_yaw += TAU / orbit_seconds * delta
	var head := Vector3(0, 1.45, 0)
	var back := Vector3(sin(_yaw), 0, cos(_yaw))
	_camera.position = head + back * orbit_distance + Vector3(0, orbit_height, 0)
	_camera.look_at(head + Vector3(0, 0.15, 0), Vector3.UP)
	var aspect := get_viewport().get_visible_rect().size.aspect()
	var half_w := tan(deg_to_rad(_camera.fov * 0.5)) * aspect
	_camera.h_offset = -(screen_x - 0.5) * 2.0 * orbit_distance * half_w


# --- Building -----------------------------------------------------------------------------

func _mat(path: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(path)
	m.set_shader_parameter("patch_noise", _noise_tex)
	return m


static func _main_property(scene: PackedScene, node_name: String, property: String) -> Variant:
	if scene == null:
		return null
	var st := scene.get_state()
	for i in st.get_node_count():
		if String(st.get_node_name(i)) != node_name:
			continue
		for p in st.get_node_property_count(i):
			if String(st.get_node_property_name(i, p)) == property:
				return st.get_node_property_value(i, p)
	return null


## Height of the ridge across it (x) and towards its far ends (z, local to the treadmill).
static func _ridge(x: float, z: float) -> float:
	var out := maxf(absf(x) - 5.5, 0.0)
	var h := -pow(out, 1.25) * 0.35
	var end := maxf(absf(z) - TILE * float(TILES) * 0.36, 0.0)
	return h - pow(end, 1.3) * 0.3 - 0.04


## Noise that repeats every TILE metres along z (sampled round a circle), so wraps never show.
static func _tile_noise(noise: FastNoiseLite, x: float, z: float) -> float:
	var a := z / TILE * TAU
	var r := TILE / TAU
	return noise.get_noise_3d(x, cos(a) * r, sin(a) * r)


func _build_ground(material: Material) -> void:
	var noise := FastNoiseLite.new()
	noise.frequency = 0.03
	noise.seed = 11
	var xs := PackedFloat32Array()
	var x := -6.0
	while x >= -340.0:
		xs.insert(0, x)
		x -= 1.5 if x > -20.0 else (6.0 if x > -120.0 else 14.0)
	var left := xs.duplicate()
	xs.append_array(PackedFloat32Array([-3.0, 0.0, 3.0])) # under the road too
	for i in range(left.size() - 1, -1, -1):
		xs.append(-left[i])
	var zs := PackedFloat32Array()
	var z0 := -TILE * float(TILES) * 0.5
	var z := z0
	while z <= -z0 + 0.01:
		zs.append(z)
		z += 6.0
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var grass_a := Color(0.5, 0.74, 0.27)
	var grass_b := Color(0.3, 0.58, 0.22)
	var dirt := Color(0.62, 0.58, 0.45)
	var rock := Color(0.56, 0.53, 0.5)
	var nx := xs.size()
	for j in zs.size():
		for i in nx:
			var px := xs[i]
			var pz := zs[j]
			var h := _ridge(px, pz)
			var k := _tile_noise(noise, px, pz) * 0.5 + 0.5
			var c := grass_a.lerp(grass_b, smoothstep(0.35, 0.7, k))
			c = c.lerp(dirt, 1.0 - smoothstep(6.0, 8.5, absf(px)))
			c = c.lerp(rock, smoothstep(0.9, 1.6, -(_ridge(px + 2.0, pz) - _ridge(px - 2.0, pz)) * signf(px) * 0.25) * 0.6)
			var dx := _ridge(px + 1.0, pz) - _ridge(px - 1.0, pz)
			var dz := _ridge(px, pz + 1.0) - _ridge(px, pz - 1.0)
			st.set_normal(Vector3(-dx, 2.0, -dz).normalized())
			st.set_color(c)
			st.add_vertex(Vector3(px, h, pz))
	for j in zs.size() - 1:
		for i in nx - 1:
			var a := j * nx + i
			st.add_index(a)
			st.add_index(a + 1)
			st.add_index(a + nx)
			st.add_index(a + 1)
			st.add_index(a + nx + 1)
			st.add_index(a + nx)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = material
	_scroll.add_child(mi)


func _build_road() -> void:
	var hw := 3.6
	_road_mat.set_shader_parameter("half_width", hw)
	var w := hw + 0.35
	var vw := w + Road.VERGE_WIDTH
	var lanes := [[-vw, -Road.VERGE_DROP], [-w, 0.0], [-hw * 0.5, 0.0], [0.0, 0.0], [hw * 0.5, 0.0], [w, 0.0], [vw, -Road.VERGE_DROP]]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var z0 := -TILE * float(TILES) * 0.5
	var rows := 0
	var z := z0
	while z <= -z0 + 0.01:
		for l: Array in lanes:
			var x: float = l[0]
			var y := _ridge(0.0, z) + 0.04 + float(l[1])
			st.set_normal((Vector3.UP + Vector3.RIGHT * signf(x) * 0.35).normalized() if absf(x) > w + 0.01 else Vector3.UP)
			st.set_uv(Vector2(x, z - z0))
			st.set_color(Color(0, 0, 0))
			st.add_vertex(Vector3(x, y, z))
		rows += 1
		z += 4.0
	var m := lanes.size()
	for i in rows - 1:
		for j in m - 1:
			var a := i * m + j
			var b := a + m
			st.add_index(a)
			st.add_index(a + 1)
			st.add_index(b)
			st.add_index(a + 1)
			st.add_index(b + 1)
			st.add_index(b)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = _road_mat
	_scroll.add_child(mi)


func _build_trees(foliage: Material, rock_mat: Material) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	# One tile's worth of trees, bushes and rocks, repeated along the whole ridge.
	var kinds := [[Placeholders.conifer(), 70, 9.0, 15.0], [Placeholders.broadleaf(5), 26, 7.0, 11.0], [Placeholders.bush(3), 40, 1.0, 2.2]]
	for kind: Array in kinds:
		var tile_items := []
		for i in int(kind[1]):
			var side := -1.0 if rng.randf() < 0.5 else 1.0
			var dist := 8.0 + pow(rng.randf(), 1.6) * 90.0
			var px := side * dist
			var pz := rng.randf() * TILE
			var sz := rng.randf_range(float(kind[2]), float(kind[3]))
			tile_items.append([px, pz, sz, rng.randf() * TAU, rng.randf()])
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.use_colors = true
		mm.mesh = kind[0]
		mm.instance_count = tile_items.size() * TILES
		var k := 0
		for t in TILES:
			var base := -TILE * float(TILES) * 0.5 + float(t) * TILE
			for it: Array in tile_items:
				var px: float = it[0]
				var pz: float = base + float(it[1])
				var sz: float = it[2]
				var xf := Transform3D(Basis(Vector3.UP, it[3]).scaled(Vector3(sz, sz, sz)), Vector3(px, _ridge(px, pz) - 0.3, pz))
				mm.set_instance_transform(k, xf)
				mm.set_instance_custom_data(k, Color(it[4], 0, 0, 0))
				mm.set_instance_color(k, Color.WHITE)
				k += 1
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = foliage
		_scroll.add_child(mmi)
	var rock_mesh := Placeholders.rock(9)
	var rmm := MultiMesh.new()
	rmm.transform_format = MultiMesh.TRANSFORM_3D
	rmm.mesh = rock_mesh
	var rocks := []
	# Whole rocks clear of the road and its sloped edge, as on the ride.
	var edge := 3.6 + 0.35 + Road.VERGE_WIDTH + 0.4
	var reach := Placeholders.reach(rock_mesh)
	for i in 7:
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var sz := rng.randf_range(1.2, 3.5)
		rocks.append([side * (edge + reach * sz + rng.randf_range(0.0, 20.0)), rng.randf() * TILE, sz, rng.randf() * TAU])
	rmm.instance_count = rocks.size() * TILES
	var r := 0
	for t in TILES:
		var base := -TILE * float(TILES) * 0.5 + float(t) * TILE
		for it: Array in rocks:
			var px: float = it[0]
			var pz: float = base + float(it[1])
			var sz: float = it[2]
			rmm.set_instance_transform(r, Transform3D(Basis(Vector3.UP, it[3]).scaled(Vector3(sz, sz * 0.7, sz)), Vector3(px, _ridge(px, pz) - 0.2 * sz, pz)))
			r += 1
	var rmi := MultiMeshInstance3D.new()
	rmi.multimesh = rmm
	rmi.material_override = rock_mat
	_scroll.add_child(rmi)


func _build_far_hills(material: Material) -> void:
	# A few green headlands and islands across the bay, and a far coast.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 44
	for i in 9:
		var ang := rng.randf() * TAU
		var dist := rng.randf_range(2500.0, 7000.0)
		var c := Vector3(cos(ang) * dist, -430.0, sin(ang) * dist)
		var w := rng.randf_range(500.0, 1400.0)
		var h := rng.randf_range(250.0, 650.0)
		Placeholders.blob(st, c, Vector3(w, h, w * rng.randf_range(0.5, 1.0)), 8, 14, Color(0.42, 0.66, 0.3), Color(0.86, 0.8, 0.62), 0.15, rng)
	st.index()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = material
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
