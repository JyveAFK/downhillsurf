extends Node3D
## Builds a run from the seed and rides it. The title screen picks the seed, mountain, path
## and time of day (GameSettings); set `override_choices` to use the ones below instead (handy
## when running this scene straight from the editor).
##
## Command line (after `--`): --seed=N, --autoplay (ride at once, no menu),
## --fast=K (K times speed), --quit-on-finish, --shots=DIR (save screenshots along the
## ride, for testing), --offroad=F (autoplay steers off onto the grass at F of the way down,
## to test stepping off), --wide / --very-close / --tight (start with that camera), --endcam=M (end orbit distance),
## --mountain=towering|long|steep|alpine, --path=thin|medium|wide,
## --time=morning|afternoon|magic|night|sunset, --tour=F,F@deg,... (stills, then quit),
## --props=res://my_props.tres (ride with that PropSet), --bends=twisty|flowing|long,
## --weather=clear|frosty|icy, --drift=F (autoplay holds the drift key at F, for testing),
## --village=yes|no (whatever the seed says), --web=yes|no (the web build's settings),
## --quality=auto|N (stay on step N of Quality.LADDER).

## Use the choices below rather than the title screen's.
@export var override_choices := false
@export var run_seed := 2026
## How the mountain is made taller:
## LONG: start mountain_scale times higher, with a road that much longer (same steepness).
## STEEP: start mountain_scale times higher on the usual length of road.
## TOWERING: the usual road, starting a bit higher on the shoulder of a big mountain whose
## summit is mountain_scale times the usual start height.
## ALPINE: a massive mountain, twice as high as LONG on a road twice as long, snow on top.
@export_enum("Towering", "Long", "Steep", "Alpine") var mountain := 0
## Twisty (the classic), Flowing (fewer, wider bends) or Long runs (long fast stretches; the
## top speed rises with it, see GameSettings.BENDS_TOP_KMH).
@export_enum("Twisty", "Flowing", "Long runs") var bends := 0
## Clear (ice only above the snow line), Frosty or Icy (patches of ice anywhere, snow lower).
@export_enum("Clear", "Frosty", "Icy") var weather := 0
## Snow line for each weather, metres: the hills are white above it and the road gets icy
## patches (thickening higher up).
@export var snow_lines := Vector3(1400.0, 800.0, 420.0)
@export_enum("Thin path", "Medium road", "Wide road") var path_width := 1
@export_enum("Morning", "Afternoon", "Magic hour", "Moonlit night", "Sunset ride") var time_of_day := 1
## How much higher than the original 430 m start (3 = about 1,300 m).
@export_range(1.0, 5.0, 0.1) var mountain_scale := 3.0
## Soft top speed on Twisty roads: drag builds up as you near it, so you ease into it.
## Tucking runs a little past it. Flowing and Long runs scale it up (90 and 120 km/h).
@export_range(20.0, 200.0, 1.0) var top_speed_kmh := 70.0
## Your own models for the scenery, rider and board (leave empty for the placeholders).
@export var props: PropSet
## The afternoon sun (the other times of day have their own).
@export_range(5.0, 80.0) var sun_elevation := 36.0
## Degrees left (-) or right (+) of straight down the course.
@export_range(-180.0, 180.0) var sun_azimuth := -38.0

@export_group("Web Build")
## The web build's lighter settings. Auto: in a browser only. On: here too, to try them out.
## (Read from the saved scene when the game starts, by the Quality autoload.)
@export_enum("Auto", "On", "Off") var web_build := 0
## The Detail a new player starts with in a computer's browser. Phones start on Phone.
@export_enum("Low", "Medium", "High", "Phone") var web_detail := 0
## How sharp the 3D picture starts, as a share of the screen's pixels across. Plants and clouds
## start to match. Automatic quality moves on from here.
@export_range(0.5, 1.0, 0.05) var web_start_sharpness := 0.8
## Smooth the edges in a browser too, when there is time to spare (it costs a lot there).
@export var web_smooth_edges := false
## Start with distant trees as imposters: about half the triangles.
@export var web_imposters := true
@export_group("Automatic Quality")
## The frame rate to hold, on the desktop as well. Speed comes before looks.
@export_range(30.0, 144.0, 1.0) var target_fps := 60.0
## The 3D picture never gets less sharp than this by itself.
@export_range(0.3, 1.0, 0.05) var lowest_sharpness := 0.5
@export_group("")

## Half the road's width for each path choice.
const HALF_WIDTHS := [1.3, 2.4, 3.6]

enum State { LOADING, MENU, RIDING, FINISHED, WAITING }

var state := State.LOADING
var course: Course
var land: Land
var field: WorldField
var town: Town

var _world: Node3D
var _rider: Rider
var _camera: ChaseCamera
var _hud: Hud
var _audio: RideAudio
var _sea: MeshInstance3D
var _mats := {}
var _noise_tex: NoiseTexture2D
var _toon_shader: Shader
var _built := ""
var _music: RideMusic
var _birds: Birds
var _daylight: Daylight
var _lamps: StreetLights
var _road: Road
var _trees: TreeField
var _scenery: Scenery
var _clouds: Clouds
## The friends on this road, and what shows while everyone waits at the top (see Friends).
var _friends: FriendRiders
var _waiting: WaitingCard
var _paused_from := State.RIDING
var _waited := 0.0
var _surf_near := 0.0
var _sea_coast: SeaCoast
var _autoplay := false
## Riding itself (demo mode, from the title screen or the end loop) until the player touches
## a control.
var _demo := false
var _idle := 0.0
var _at_end := false
var _quit_on_finish := false
var _shots_dir := ""
var _shot_marks: Array[float] = []
var _stage_ms := 0
var _tour: Array[float] = []
var _tour_yaw: Array[float] = []
var _look_drag := Vector2.ZERO
var _offroad := -1.0
var _drift_arg := 0.0
var _village_arg := -1 # --village=yes|no overrides the seed (testing)
var _snow: CPUParticles3D
var _snow_amount := 0
var _camera_arg := -1
var _endcam_arg := -1.0


func _ready() -> void:
	if not override_choices:
		run_seed = GameSettings.ride_seed
		mountain = GameSettings.mountain
		path_width = GameSettings.path_width
		time_of_day = GameSettings.time_of_day
		bends = GameSettings.bends
		weather = GameSettings.weather
	_demo = GameSettings.demo
	GameSettings.demo = false
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="):
			run_seed = int(arg.get_slice("=", 1))
		elif arg == "--autoplay":
			_autoplay = true
		elif arg == "--demo":
			_demo = true # as if left on the title screen: rides itself, loops at the end
		elif arg.begins_with("--fast="):
			Engine.time_scale = float(arg.get_slice("=", 1))
		elif arg.begins_with("--imposters="):
			GameSettings.tree_imposters = arg.get_slice("=", 1) == "yes"
		elif arg.begins_with("--forest="):
			GameSettings.forest = clampi(["normal", "thick"].find(arg.get_slice("=", 1).to_lower()), 0, 1)
		elif arg.begins_with("--offroad="):
			_offroad = float(arg.get_slice("=", 1))
		elif arg.begins_with("--mountain="):
			var m: int = ["towering", "long", "steep", "alpine"].find(arg.get_slice("=", 1).to_lower())
			if m >= 0:
				mountain = m
		elif arg.begins_with("--drift="):
			_drift_arg = float(arg.get_slice("=", 1)) # autoplay holds the drift key (testing)
		elif arg.begins_with("--village="):
			_village_arg = 1 if arg.get_slice("=", 1).to_lower() in ["yes", "1", "on", "true"] else 0
		elif arg.begins_with("--bends="):
			var m: int = ["twisty", "flowing", "long"].find(arg.get_slice("=", 1).to_lower())
			if m >= 0:
				bends = m
		elif arg.begins_with("--weather="):
			var m: int = ["clear", "frosty", "icy"].find(arg.get_slice("=", 1).to_lower())
			if m >= 0:
				weather = m
		elif arg.begins_with("--props="):
			var ps := load(arg.get_slice("=", 1)) as PropSet
			if ps != null:
				props = ps
		elif arg.begins_with("--path="):
			var m: int = ["thin", "medium", "wide"].find(arg.get_slice("=", 1).to_lower())
			if m >= 0:
				path_width = m
		elif arg.begins_with("--time="):
			var m: int = ["morning", "afternoon", "magic", "night", "sunset"].find(arg.get_slice("=", 1).to_lower())
			if m >= 0:
				time_of_day = m
		elif arg == "--wide":
			_camera_arg = ChaseCamera.Style.WIDE
		elif arg == "--very-close":
			_camera_arg = ChaseCamera.Style.VERY_CLOSE
		elif arg == "--tight":
			_camera_arg = ChaseCamera.Style.TIGHT
		elif arg.begins_with("--endcam="):
			_endcam_arg = float(arg.get_slice("=", 1))
		elif arg == "--quit-on-finish":
			_quit_on_finish = true
		elif arg.begins_with("--tour="):
			# Each point is a run fraction, optionally @degrees to look round as if stepped off.
			for f in arg.get_slice("=", 1).split(","):
				_tour.append(float(f.get_slice("@", 0)))
				_tour_yaw.append(float(f.get_slice("@", 1)) if "@" in f else NAN)
		elif arg.begins_with("--shots="):
			_shots_dir = arg.get_slice("=", 1)
			_shot_marks = [0.002, 0.08, 0.2, 0.3, 0.45, 0.6, 0.72, 0.85, 0.93, 0.995]
	if Friends.is_on() and Friends.phase == Friends.Phase.TITLE:
		_share_choices()
		Friends.begin() # the host's next ride (the others come here by follow())
	Friends.note = func() -> PackedByteArray: return FriendRider.pack(_rider, state == State.MENU)
	Friends.changed.connect(_on_friends_changed)
	props = PropModels.apply(props) # your own models from the Models dock
	_make_materials()
	_daylight = Daylight.new()
	_daylight.sun = $Sun
	_daylight.env = ($WorldEnvironment as WorldEnvironment).environment
	_daylight.sky = _daylight.env.sky.sky_material as ShaderMaterial
	_daylight.clouds = _mats.cloud
	_daylight.water = _mats.water as ShaderMaterial # (null for a material of your own that isn't a shader)
	_daylight.afternoon_elevation = sun_elevation
	_daylight.afternoon_azimuth = sun_azimuth
	_world = Node3D.new()
	_world.name = "World"
	add_child(_world)
	_rider = Rider.new()
	_rider.name = "Rider"
	add_child(_rider)
	_rider.finished.connect(_on_finished)
	_rider.arrived.connect(_on_arrived)
	_rider.stepped_off.connect(func() -> void: print("[Rider] stepped off onto the grass at %.0f%%" % [100.0 * _rider.s / _rider.course.length]))
	_rider.hopped_on.connect(func() -> void: print("[Rider] hopped back on"))
	_rider.stepped_off.connect(func() -> void: _snap_later("stepped_off", 3.5))
	_camera = ChaseCamera.new()
	_camera.name = "ChaseCamera"
	_camera.rider = _rider
	_camera.near = 0.15
	_camera.far = 30000.0
	_camera.cull_mask &= ~(1 << (Hud.DIAL_LAYER - 1)) # the 3D speed dial has its own camera
	add_child(_camera)
	_camera.current = true
	_camera.style = (_camera_arg if _camera_arg >= 0 else GameSettings.camera_style) as ChaseCamera.Style
	_camera.end_distance = _endcam_arg if _endcam_arg > 0.0 else GameSettings.end_camera_distance
	_camera.depth_blur = GameSettings.depth_blur_on()
	if GameSettings.phone():
		_camera.far = 15000.0 # (Quality sees to its shadows, edges and glow)
	_hud = Hud.new()
	add_child(_hud)
	_hud.resume_requested.connect(_resume)
	_hud.restart_requested.connect(func() -> void: _on_ride_requested(run_seed))
	_hud.new_seed_requested.connect(func() -> void: _on_ride_requested(run_seed + 1))
	_hud.title_requested.connect(_to_title)
	_hud.use_dial(props.speed_dial if props != null else null)
	_waiting = WaitingCard.new()
	_hud.add_child(_waiting)
	_on_friends_changed()
	_audio = RideAudio.new()
	add_child(_audio)
	_music = RideMusic.new()
	add_child(_music)
	_birds = Birds.new()
	_birds.name = "Birds"
	add_child(_birds)
	_birds.gulls_passing.connect(func() -> void: _audio.gull_call())
	GameSettings.changed.connect(_on_settings_changed)
	Quality.changed.connect(_on_quality_changed)
	await _build(run_seed)
	if not _tour.is_empty():
		await _run_tour()
		return
	_start_ride()


# --- Materials and light -----------------------------------------------------------------

func _make_materials() -> void:
	_noise_tex = NoiseTexture2D.new()
	_noise_tex.width = 256
	_noise_tex.height = 256
	_noise_tex.seamless = true
	_noise_tex.generate_mipmaps = true
	var n := FastNoiseLite.new()
	n.frequency = 0.012
	n.fractal_octaves = 4
	_noise_tex.noise = n
	_toon_shader = load("res://shaders/toon.gdshader")
	_mats.terrain = _shader_mat("res://shaders/terrain.gdshader")
	_mats.road = _shader_mat("res://shaders/road.gdshader")
	_mats.water = _shader_mat("res://shaders/water.gdshader")
	_mats.cloud = _shader_mat("res://shaders/cloud.gdshader")
	_mats.cloud.set_shader_parameter("base_height", 0.0)
	_mats.cloud.set_shader_parameter("cloud_height", 0.7)
	_mats.toon = _shader_mat("res://shaders/toon.gdshader")
	_mats.concrete = _shader_mat("res://shaders/toon.gdshader")
	_mats.concrete.set_shader_parameter("albedo", Color(0.82, 0.8, 0.76))
	_mats.concrete.set_shader_parameter("darken_in_tunnel", 0.0)
	_mats.tube = _shader_mat("res://shaders/toon.gdshader")
	_mats.tube.set_shader_parameter("albedo", Color(0.55, 0.53, 0.5))
	_mats.tube.set_shader_parameter("darken_in_tunnel", 1.0)
	_mats.tube.set_shader_parameter("sun_amount", 0.0)
	_mats.rock = _shader_mat("res://shaders/toon.gdshader")
	_mats.rock.set_shader_parameter("albedo", Color(1.0, 0.93, 0.82))
	_mats.rail = _shader_mat("res://shaders/toon.gdshader")
	_mats.rail.set_shader_parameter("rim_strength", 0.5)
	_mats.lamp = _shader_mat("res://shaders/toon.gdshader")
	_mats.lamp.set_shader_parameter("emission", Color(1.0, 0.8, 0.45) * 1.6)
	_mats.foliage = _shader_mat("res://shaders/foliage.gdshader")
	_mats.foliage.set_shader_parameter("sway", 0.012)
	_mats.foliage.set_shader_parameter("sway_height", 1.0)
	_mats.grass = _shader_mat("res://shaders/foliage.gdshader")
	_mats.grass.set_shader_parameter("sway", 0.08)
	_mats.grass.set_shader_parameter("sway_height", 1.0)
	# Materials of your own from the PropSet replace the built-in ones (see prop_set.gd).
	if props != null:
		for slot: String in ["road", "concrete", "tube", "rail", "terrain", "water"]:
			var m: Material = props.get(slot + "_material")
			if m != null:
				_mats[slot] = m


## Sets a shader uniform when the material is a shader (your own materials may not be).
static func _param(m: Material, uniform: String, value: Variant) -> void:
	if m is ShaderMaterial:
		(m as ShaderMaterial).set_shader_parameter(uniform, value)


func _shader_mat(path: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(path)
	m.set_shader_parameter("patch_noise", _noise_tex)
	return m


# --- Building a run ----------------------------------------------------------------------

func _build(p_seed: int) -> void:
	state = State.LOADING
	run_seed = p_seed
	GameSettings.ride_seed = run_seed
	# Cover the screen while the world is built, so it is never seen going together.
	_hud.show_cover(true)
	_world.visible = false
	get_viewport().disable_3d = true # nothing to see yet: leave the time to the building
	for c in _world.get_children():
		c.queue_free()
	await get_tree().process_frame
	var t0 := Time.get_ticks_msec()
	_stage_ms = t0
	_progress("Planning the road", 0, 1)
	course = Course.new()
	course.half_width = HALF_WIDTHS[path_width]
	var base_len := 3600.0
	var base_h := 430.0
	match mountain:
		1: # Long
			course.length = base_len * mountain_scale
			course.start_elevation = base_h * mountain_scale
		2: # Steep
			course.length = base_len
			course.start_elevation = base_h * mountain_scale
		3: # Alpine
			course.length = base_len * mountain_scale * 2.0
			course.start_elevation = base_h * mountain_scale * 2.0
		_:
			course.length = base_len
			course.start_elevation = base_h * lerpf(1.0, mountain_scale, 0.25)
	course.bends = bends
	course.generate(run_seed)
	course.plan_ice(snow_lines[weather], [0.0, 0.42, 0.8][weather])
	# A tunnel gateway of your own: measured now, so the ground is shaped round its size.
	var gate := Road.portal_choice(props, path_width, HALF_WIDTHS)
	if gate[0] != null:
		var box := Road.scene_bounds(gate[0])
		var sc: float = gate[1]
		var tube_top := 6.6 * Road.scale_for(course.half_width)
		course.portal_top = maxf(box.end.y * sc, tube_top + 1.0)
		course.portal_half_wide = maxf(maxf(-box.position.x, box.end.x) * sc, course.half_width + 1.3 + 0.6)
		print("[Downhill] tunnel gateway %s at %.2fx: %.1f m wide, %.1f m tall" % [gate[0].resource_path.get_file(), sc, course.portal_half_wide * 2.0, course.portal_top])
	land = Land.new(course)
	var big := mountain_scale * (2.0 if mountain == 3 else 1.0)
	land.ridge_height = 320.0 * lerpf(1.0, big, 0.35)
	land.peak_height = maxf(base_h * big, course.start_elevation + 380.0)
	land.place_peak()
	field = WorldField.new(course, land, 320.0)
	_log("road %.0f m, %d tunnels, grid %dx%d" % [course.length, course.tunnels.size(), field.nx, field.nz])
	var marks := []
	for h in course.hairpins:
		marks.append("hairpin %.3f" % (h / course.length))
	for tn in course.tunnels:
		marks.append("tunnel %.3f-%.3f" % [tn.x / course.length, tn.y / course.length])
	print("[Downhill] ", ", ".join(marks))
	await field.build(get_tree(), _progress)
	_log("land shaped")
	var terrain := Terrain.new()
	terrain.name = "Terrain"
	terrain.material = _mats.terrain
	_world.add_child(terrain)
	await terrain.build(field, land, course, get_tree(), _progress)
	_log("ground built")
	_progress("Laying the road", 0, 1)
	await get_tree().process_frame
	var road := Road.new()
	_road = road
	road.name = "Road"
	road.path_width = path_width
	road.rail_style = Road.RailStyle.WOOD if path_width == 0 else Road.RailStyle.METAL
	if props != null:
		road.rail_section = props.rail_section
		road.rail_post = props.rail_post
		road.rail_post_spacing = props.rail_post_spacing
		road.end_structure = props.end_structure
	road.portal_scene = gate[0]
	road.portal_scale = gate[1]
	_param(_mats.road, "half_width", course.half_width)
	_param(_mats.road, "centre_line", 1.0 if path_width == 2 else 0.0)
	_param(_mats.road, "edge_lines", 0.0 if path_width == 0 else 1.0)
	_param(_mats.road, "gravel", 1.0 if path_width == 0 else 0.0)
	# The main road gets the ice (its own copy of the material; the town's roads stay dry).
	var road_mat: Material = _mats.road.duplicate()
	_param(road_mat, "ice_tex", course.ice_texture())
	_param(road_mat, "ice_count", float(course.ice.size()))
	_param(road_mat, "ice_step", Course.ICE_STEP)
	_param(road_mat, "ice_strength", 1.0)
	road.road_material = road_mat
	_param(_mats.terrain, "snow_line", snow_lines[weather])
	road.concrete_material = _mats.concrete
	road.rail_material = _mats.rail
	road.lamp_material = _mats.lamp
	road.tube_material = _mats.tube
	_world.add_child(road)
	road.build(course, field)
	_rider.rails = road.rails
	_log("road built")
	_progress("Planting trees and building cottages", 0, 1)
	await get_tree().process_frame
	var scenery := Scenery.new()
	scenery.name = "Scenery"
	scenery.foliage_material = _mats.foliage
	scenery.grass_material = _mats.grass
	scenery.toon_material = _mats.toon
	scenery.rock_material = _mats.rock
	scenery.detail = GameSettings.detail_factor()
	scenery.forest = GameSettings.FOREST_AMOUNT[GameSettings.forest]
	scenery.snow_line = snow_lines[weather]
	_world.add_child(scenery)
	scenery.build(course, field, land, road, props)
	_scenery = scenery
	_trees = scenery.tree_field
	await _trees.show_imposters(GameSettings.tree_imposters)
	_log("scenery placed")
	_progress("Building the town", 0, 1)
	await get_tree().process_frame
	town = Town.new()
	town.name = "Town"
	town.village = Town.seed_has_village(run_seed) if _village_arg < 0 else _village_arg == 1
	_world.add_child(town)
	town.build(course, field, _mats.terrain, _mats.toon, _mats.foliage, _mats.road, props)
	town.moved.connect(_on_town_moved)
	_lamps = StreetLights.new()
	_lamps.name = "StreetLights"
	_lamps.scene = props.street_light if props != null else null
	_world.add_child(_lamps)
	_lamps.build(course, field, road.rails, scenery.cottage_positions())
	for xf in town.lamp_spots():
		_lamps.add_lamp(town, xf)
	for xf in town.square_lamp_spots():
		_lamps.add_lamp(town, xf)
	_log("%d street lights" % _lamps.count())
	# The island out in the bay, in its true place for the whole ride.
	var island := BayIsland.new()
	island.name = "BayIsland"
	_world.add_child(island)
	var sq := town.square_frame()
	island.build(town.stop_point(), sq.basis.x, -sq.basis.z, func(x: float, z: float) -> float:
		var local := Vector3(x, 0.0, z) - town.true_origin
		return maxf(land.height(x, z), town.land_height(local.x, local.z)), _mats.toon, props, run_seed)
	_sea = MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(70000, 70000)
	_sea.mesh = plane
	_sea.material_override = _mats.water
	_sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mid := course.position(course.length * 0.5)
	_sea.position = Vector3(mid.x, 0.0, mid.z)
	_world.add_child(_sea)
	_sea_coast = SeaCoast.new()
	await _sea_coast.build(land, get_tree(), _progress)
	_param(_mats.water, "coast_tex", _sea_coast.texture)
	var r := _sea_coast.rect
	_param(_mats.water, "coast_rect", Vector4(r.position.x, r.position.y, r.size.x, r.size.y))
	var clouds := Clouds.new()
	_clouds = clouds
	clouds.material = _mats.cloud
	_world.add_child(clouds)
	clouds.build(run_seed, Vector3(mid.x, 0.0, mid.z), Vector3(0, 0, -1), maxf(course.start_elevation - 430.0, 0.0) * 0.8)
	_log("town and sky done")
	_rider.setup(course, props)
	_rider.field = field
	# Faster roads: a higher soft top speed, and less drag so you can reach it.
	var top_kmh: float = top_speed_kmh * GameSettings.BENDS_TOP_KMH[bends] / 70.0
	_rider.top_speed = top_kmh / 3.6
	_rider.drag = Rider.DRAG * pow(top_speed_kmh / top_kmh, 2.0)
	_rider.coast_lead = 60.0
	_rider.coast = Course.along(town.coast_points(_rider.coast_lead), course.half_width)
	_rider.end_stop_s = _rider.coast.closest_s(town.stop_point())
	_friends = FriendRiders.new()
	_friends.name = "Friends"
	_friends.player = _rider
	_friends.props = props
	_friends.town = town
	_world.add_child(_friends)
	Friends.road_end = course.points[course.last_index()]
	_camera.field = field
	_daylight.time = time_of_day
	_daylight.weather = weather
	_daylight._last_mix = -1.0
	_daylight.update(0.0)
	_set_snowfall([0, 220, 650][weather])
	_camera.snap()
	_on_quality_changed()
	get_viewport().disable_3d = false
	_birds.setup(run_seed)
	_hud.warm_dial(true)
	# (With the world still hidden, so that each of these frames is a light one.)
	await WarmUp.run(self, _camera, time_of_day >= GameSettings.TimeOfDay.MAGIC_HOUR, _progress, [_birds.material()])
	_log("shaders ready")
	_world.visible = true
	# Let a couple of frames draw (and the camera settle) under the cover, then lift it.
	for i in 3:
		_camera.follow(0.1)
		await get_tree().process_frame
	_hud.warm_dial(false)
	_hud.show_cover(false)
	Quality.settle(1.5)
	_built = _build_key()
	_hud.hide_loading()
	var icy := 0
	for v in course.ice:
		if v > 0.5:
			icy += 1
	print("[Downhill] seed %d ready in %.1f s (%s, %s, %s, %s, %s; ice on %.0f%% of the road)" % [run_seed, (Time.get_ticks_msec() - t0) / 1000.0,
		GameSettings.MOUNTAIN_NAMES[mountain], GameSettings.PATH_NAMES[path_width], GameSettings.BENDS_NAMES[bends], GameSettings.WEATHER_NAMES[weather], GameSettings.TIME_NAMES[time_of_day], 100.0 * icy / maxf(course.ice.size(), 1.0)])


## Snow drifting down round the camera in frosty and icy weather (`amount` flakes; 0 = none).
func _set_snowfall(amount: int) -> void:
	if _snow == null:
		_snow = CPUParticles3D.new()
		var q := SphereMesh.new() # round flakes (a few faces each)
		q.radius = 0.06
		q.height = 0.12
		q.radial_segments = 6
		q.rings = 3
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.vertex_color_use_as_albedo = true
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		q.material = m
		_snow.mesh = q
		_snow.local_coords = false
		_snow.lifetime = 5.0
		_snow.preprocess = 5.0
		_snow.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		_snow.emission_box_extents = Vector3(18.0, 6.0, 18.0)
		_snow.direction = Vector3(0.3, -1.0, 0.1)
		_snow.spread = 25.0
		_snow.initial_velocity_min = 0.8
		_snow.initial_velocity_max = 1.6
		_snow.gravity = Vector3(0, -0.6, 0)
		_snow.scale_amount_min = 0.6
		_snow.scale_amount_max = 1.5
		_snow.color = Color(1, 1, 1, 0.85)
		_snow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_snow.position = Vector3(0, 6.0, -10.0)
		_camera.add_child(_snow)
	_snow_amount = amount
	_snow.emitting = amount > 0
	_snow.visible = amount > 0
	if amount > 0:
		_snow.amount = amount


func _build_key() -> String:
	return "%d/%d/%d/%d/%d/%d/%d" % [run_seed, mountain, path_width, GameSettings.detail, bends, weather, GameSettings.forest]


func _progress(label: String, done: int, total: int) -> void:
	_hud.set_loading(label, done, total)


func _log(what: String) -> void:
	var now := Time.get_ticks_msec()
	print("[Downhill] %s (%.2f s)" % [what, (now - _stage_ms) / 1000.0])
	_stage_ms = now


# --- Riding ------------------------------------------------------------------------------

func _on_ride_requested(p_seed: int, following := false) -> void:
	if state == State.LOADING or (Friends.follows() and not following):
		return # (With friends, the one whose ride it is picks the next.)
	if Friends.is_host():
		_share_choices()
		GameSettings.ride_seed = p_seed
		Friends.begin()
	_hud.hide_cards()
	get_tree().paused = false
	run_seed = p_seed
	if _build_key() != _built:
		_music.stop()
		await _build(p_seed)
	_start_ride()


func _start_ride() -> void:
	_rider.reset()
	town.reset()
	if Friends.is_on():
		_line_up()
	_camera.snap()
	_at_end = false
	_idle = 0.0
	if _daylight.time != time_of_day:
		_daylight.time = time_of_day
		_daylight._last_mix = -1.0
		_daylight.update(0.0)
	_hud.hide_cards()
	_birds.setup(run_seed)
	if Friends.is_on():
		Friends.phase = Friends.Phase.WAITING
		_waited = 0.0
		state = State.WAITING
	else:
		_set_off()


func _set_off() -> void:
	_waiting.stop()
	_rider.riding = true
	state = State.RIDING
	Friends.phase = Friends.Phase.RIDING if Friends.is_on() else Friends.Phase.TITLE
	_music.start(run_seed)
	print("[Music] ", _music.description)


# --- With friends (see Friends) ----------------------------------------------------------

## The ride the friends get is the one ridden here, also when it was picked in the editor.
func _share_choices() -> void:
	GameSettings.ride_seed = run_seed
	GameSettings.mountain = mountain
	GameSettings.bends = bends
	GameSettings.weather = weather
	GameSettings.path_width = path_width
	GameSettings.time_of_day = time_of_day


## Goes on to the ride that the host has picked.
func _follow() -> void:
	Friends.follow()
	mountain = GameSettings.mountain
	bends = GameSettings.bends
	weather = GameSettings.weather
	path_width = GameSettings.path_width
	time_of_day = GameSettings.time_of_day
	print("[Friends] on to %s's ride: seed %d" % [Friends.friend_name(Friends.host_number()), GameSettings.ride_seed])
	_on_ride_requested(GameSettings.ride_seed, true)


## Everyone's own place at the top, two by two with the host at the back, who then sees them
## all, and in the end square.
func _line_up() -> void:
	var place := posmod(Friends.room.intNumber - 1, 8)
	var row := floori(place / 2.0)
	_rider.s = 6.0 + 3.0 * row
	_rider.lateral = course.half_width * (0.42 if place % 2 == 0 else -0.42)
	# 0, 3 m further, 3 m before, 6 m further...
	_rider.stop_s = _rider.end_stop_s + 3.0 * ceilf(place / 2.0) * (1.0 if place % 2 == 1 else -1.0)
	_rider.step(0.0)


## Waiting at the top until the host sets the group off.
func _wait(delta: float) -> void:
	_waited += delta
	var at := Friends.start_time()
	var host := Friends.host_about()
	if Friends.follows() and not host.is_empty() and int(host.phase) == Friends.Phase.RIDING and int(host.ride) == Friends.ride_number and (is_inf(at) or Friends.now() > at + 1.5):
		# They have set off already: start just behind them.
		var lead := _friends.host()
		if (lead != null and lead.is_known()) or _waited > 4.0:
			if lead != null:
				_start_behind(lead)
			_set_off()
		return
	if Friends.now() >= at or (Friends.is_host() and Friends.group().is_empty()) or not (Friends.is_host() or Friends.follows()):
		if Friends.is_host() and is_inf(Friends.go_at):
			Friends.go_at = Friends.now()
		_set_off()
		return
	if Friends.is_host() and (Input.is_action_just_pressed("push") or _hud.touch_push > 0.5 or ((_autoplay or _demo) and Friends.all_ready() and _waited > 1.0)):
		Friends.go()
	_waiting.show_group(at - Friends.now())


func _start_behind(lead: FriendRider) -> void:
	if lead.whole_s() < 60.0:
		return # hardly gone: the usual start will do
	_rider.s = minf(lead.whole_s() - 12.0, course.finish_s() - 60.0)
	_rider.lateral = clampf(-signf(lead.lateral) * 0.4, -0.5, 0.5) * course.half_width
	_rider.speed = maxf(lead.speed, 4.0)
	_rider.step(0.0)
	town.jump_to(_rider.s, _rider.world_position())
	_camera.snap()
	print("[Friends] starting behind %s at %.0f m" % [lead.friend_name, _rider.s])


func _on_friends_changed() -> void:
	_hud.set_follows(Friends.follows())


func _pause() -> void:
	if state != State.RIDING and state != State.WAITING:
		return
	_paused_from = state
	_waiting.stop()
	state = State.MENU
	_hud.show_menu("Seed %d · %s · %s · %s · %s · %s\nMusic: %s" % [run_seed, GameSettings.MOUNTAIN_NAMES[mountain], GameSettings.PATH_NAMES[path_width], GameSettings.BENDS_NAMES[bends], GameSettings.WEATHER_NAMES[weather], GameSettings.TIME_NAMES[time_of_day], _music.description])


func _resume() -> void:
	if state != State.MENU:
		return
	_hud.close_menu()
	state = _paused_from
	# Settings may have changed in the options.
	_camera.style = GameSettings.camera_style as ChaseCamera.Style
	_camera.end_distance = GameSettings.end_camera_distance
	_camera.depth_blur = GameSettings.depth_blur_on()


func _to_title() -> void:
	if Friends.follows():
		Friends.leave()
		Friends.restore_choices()
	GameSettings.save_settings()
	get_tree().change_scene_to_file("res://game/title.tscn")


## The ride is done as you roll into the village: show the stats while you coast on.
func _on_arrived() -> void:
	var t := _rider.arrival_time
	_music.resolve()
	print("[Downhill] arrived: %s mountain, %s, ride %.1f s, arriving at %.0f km/h, top speed %.0f km/h, stepped off %d times, %.0f s on the grass, town moved %d times, hidden %.0f%% of the ride" % [
		GameSettings.MOUNTAIN_NAMES[mountain], GameSettings.PATH_NAMES[path_width], t, _rider.speed * 3.6, _rider.top_speed_reached * 3.6, _rider.step_offs, _rider.grass_time, town.moves, 100.0 * town.hidden_seconds / maxf(t, 0.001)])
	if _autoplay and _shots_dir == "" and not _quit_on_finish:
		return
	_snap_later("arrived", 6.0)
	_snap_later("coasting", 30.0)
	_hud.show_finish({
		"seconds": t, "seed": run_seed, "mountain": GameSettings.MOUNTAIN_NAMES[mountain],
		"top_kmh": _rider.top_speed_reached * 3.6, "km": course.length / 1000.0,
		"drop": course.start_elevation, "step_offs": _rider.step_offs,
	})


## Rolled to a stop on the seafront.
func _on_finished() -> void:
	var past := course.length - course.finish_s() + (_rider.s - _rider.coast_lead if _rider.coasting else _rider.s - course.length)
	print("[Downhill] came to a stop %.0f m past the finish%s" % [past, " on the seafront" if _rider.coasting else ""])
	if _quit_on_finish:
		await get_tree().create_timer(0.5 * Engine.time_scale).timeout
		get_tree().quit()
		return
	_at_end = true
	_idle = 0.0
	_snap_later("ending_wave", 2.0)
	_snap_later("ending_orbit1", 15.0)
	_snap_later("ending_orbit2", 35.0)
	_snap_later("ending_orbit3", 50.0)
	if _autoplay and _shots_dir == "" and not Friends.is_on():
		await get_tree().create_timer(3.0 * Engine.time_scale).timeout
		_start_ride()
		return


func _on_town_moved(from_extra: float, to_extra: float) -> void:
	if (_hud.debug_visible or _quit_on_finish) and absf(to_extra - from_extra) > 25.0:
		print("[Town] moved while hidden at %.0f%%: %.0f m -> %.0f m beyond its true place" % [100.0 * _rider.s / course.length, from_extra, to_extra])


func _input(event: InputEvent) -> void:
	if GameSettings.is_player_input(event):
		_idle = 0.0
		_demo = false # the player takes over


## After a minute stopped at the end with no input, move on: the next seed and the next
## time of day, riding itself, so the game loops on its own like a demo.
func _loop_on() -> void:
	_at_end = false
	time_of_day = GameSettings.next_time(time_of_day)
	GameSettings.time_of_day = time_of_day
	GameSettings.ride_seed = run_seed + 1
	GameSettings.save_settings()
	_demo = true
	print("[Downhill] no input for a minute at the end: on to seed %d, %s" % [run_seed + 1, GameSettings.TIME_NAMES[time_of_day]])
	_on_ride_requested(run_seed + 1)


func _unhandled_input(event: InputEvent) -> void:
	# Looking around while off the board: drag with any mouse button, or a finger.
	if _rider != null and (_rider.mode == Rider.Mode.OFF or _rider.has_arrived):
		if event is InputEventMouseMotion and event.button_mask != 0:
			_look_drag += event.relative * 0.005
		elif event is InputEventScreenDrag:
			_look_drag += event.relative * 0.006
	if event.is_action_pressed("pause"):
		if state == State.RIDING or state == State.WAITING:
			_pause()
		elif state == State.MENU and not _hud.back():
			_resume()
		return
	if event.is_action_pressed("camera") and state != State.LOADING:
		_camera.style = ((_camera.style + 1) % GameSettings.CAMERA_NAMES.size()) as ChaseCamera.Style
		return
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_F3:
			_hud.debug_visible = not _hud.debug_visible
		KEY_F4:
			GameSettings.tree_imposters = not GameSettings.tree_imposters
			GameSettings.apply()
			GameSettings.save_settings()
		KEY_M:
			_audio.set_muted(not _audio.muted)
		KEY_B:
			GameSettings.speed_blur = not GameSettings.speed_blur
			GameSettings.save_settings()
		KEY_R:
			if state == State.RIDING or state == State.FINISHED:
				_on_ride_requested(run_seed)
		KEY_N:
			if state == State.RIDING or state == State.FINISHED:
				_on_ride_requested(run_seed + 1)


## Lean from a stick or keys (-1..1): a soft curve, so a small push on a stick leans a
## little and the full throw (or a key) still leans fully. Godot already scales the stick
## from its deadzone, so it starts from zero.
@export_range(1.0, 3.0) var stick_response := 1.6


func stick_curve(v: float) -> float:
	return signf(v) * pow(absf(v), stick_response)


func _process(delta: float) -> void:
	if course == null or state == State.LOADING:
		return
	if Friends.should_follow():
		_follow()
		return
	if state == State.MENU:
		_music.in_tunnel = true # hushed while paused
		return
	if state == State.WAITING:
		_wait(delta)
	if state == State.RIDING and _at_end and not _autoplay and not Friends.is_on():
		_idle += delta # (game time, so --fast tests it quickly)
		if _idle >= GameSettings.IDLE_SECONDS:
			_loop_on()
			return
	if state == State.RIDING:
		Quality.watch()
		var lean := clampf(stick_curve(Input.get_axis("lean_left", "lean_right")) + _hud.touch_lean + _hud.tilt_lean(), -1.0, 1.0)
		var brake := Input.get_action_strength("brake") + _hud.touch_brake
		var push := Input.get_action_strength("push") + _hud.touch_push
		var drift := Input.get_action_strength("drift") + _hud.touch_drift
		if _autoplay or _demo:
			drift = _drift_arg
			lean = 0.0
			brake = 0.0
			push = 1.0 if _rider.speed < 3.0 and not _rider.coasting else 0.0
			if _offroad >= 0.0 and _rider.s > _offroad * course.length:
				lean = 1.0 # wander out onto the grass, then ride on as normal
				push = 0.0
			if _rider.mode == Rider.Mode.OFF:
				_offroad = -1.0
				push = 1.0 if _rider.off_time > 4.0 else 0.0
			if _rider.has_arrived:
				push = 0.0 # coast in and stay at the end
		if _rider.has_arrived:
			# The ride is over: the path steers. Lean keys and drags turn the close orbit.
			var turn := Vector2(-lean * 1.2 * delta, 0.0) + Vector2(-_look_drag.x, _look_drag.y)
			if turn != Vector2.ZERO:
				_camera.end_drag(turn)
			lean = 0.0
		elif _rider.mode == Rider.Mode.OFF:
			# Off the board: lean keys and drags look around instead.
			_camera.look_yaw += lean * 1.4 * delta
			_camera.look_yaw += _look_drag.x
			_camera.look_pitch -= _look_drag.y
			lean = 0.0
		_look_drag = Vector2.ZERO
		_rider.input_lean = clampf(lean, -1.0, 1.0)
		_rider.input_brake = clampf(brake, 0.0, 1.0)
		_rider.input_push = clampf(push, 0.0, 1.0)
		_rider.input_drift = clampf(drift, 0.0, 1.0)
	else:
		_rider.input_lean = 0.0
		_rider.input_brake = 0.0
		_rider.input_push = 0.0
		_rider.input_drift = 0.0
	# Small fixed steps keep the ride the same at any frame rate or --fast speed.
	var left := delta
	while left > 0.0:
		var dt := minf(left, 1.0 / 60.0)
		_rider.step(dt)
		left -= dt
	_camera.follow(delta)
	# Rough ground off the road: the view shakes a little (and the board, spray, sound and
	# dial needle with it), more the faster you go.
	var rough := _rider.rough if state == State.RIDING else 0.0
	_camera.v_offset = randf_range(-1.0, 1.0) * 0.022 * rough
	_camera.h_offset = randf_range(-1.0, 1.0) * 0.01 * rough
	_hud.set_rough(rough)
	var ride_s := course.length if _rider.coasting else _rider.s
	var dark := course.tunnel_ramp(ride_s, 10.0)
	RenderingServer.global_shader_parameter_set("tunnel_dark", dark)
	if town:
		town.update(delta, _camera, ride_s, _rider.world_position())
		_param(_mats.water, "town_offset", town.position)
		var inland := town.inland_distance(_camera.global_position)
		_surf_near = 1.0 - smoothstep(40.0, 600.0, inland)
		var stopped := _rider.arrival_time if _rider.has_arrived else _rider.ride_time
		town.set_clock(_daylight.clock_hours(clampf(ride_s / course.length, 0.0, 1.0), stopped), stopped)
	if _snow != null and _snow_amount > 0:
		# No snow falling inside the tunnels, and none down by the sea: it thins out as the
		# road comes down to the last couple of hundred metres above the water and the shore.
		var above_sea := _camera.global_position.y # the sea is at 0
		var by_sea := maxf(1.0 - smoothstep(40.0, 220.0, above_sea), _surf_near)
		var k := 1.0 - by_sea
		_snow.color.a = 0.85 * k
		_snow.visible = dark < 0.6 and k > 0.01
		_snow.emitting = dark < 0.3 and k > 0.05
	_audio.update(delta, _rider.speed if state == State.RIDING else 0.0, dark > 0.5, rough, _rider.drift * lerpf(0.5, 1.0, _rider.ice), _rider.ice)
	_audio.update_surf(delta, _surf_near)
	_music.speed = clampf(_rider.speed / 18.0, 0.0, 1.0)
	_music.openness = lerpf(_music.openness, 0.0 if town.hidden else 1.0, 1.0 - exp(-delta * 0.5))
	_music.in_tunnel = dark > 0.5
	_daylight.update(clampf(ride_s / course.length, 0.0, 1.0))
	_lamps.update(delta, _camera.global_position, _daylight.lights)
	if state == State.RIDING:
		var coastal := maxf(_surf_near, smoothstep(0.82, 0.95, ride_s / course.length))
		_birds.update(delta, _rider.world_position(), _rider.course.forward(_rider.s), coastal)
	var blur := clampf((_rider.speed - 7.0) / 10.0, 0.0, 1.0) if GameSettings.speed_blur_on() and state == State.RIDING else 0.0
	_hud.set_blur(blur)
	_hud.set_speed(_rider.speed * 3.6 if state == State.RIDING else -1.0)
	# No words during the ride (nothing to translate): the controls are on the title screen,
	# and running onto the grass is felt (judder, spray, crunch) rather than read.
	if _hud.debug_visible:
		_hud.set_debug("seed %d   %.0f / %.0f m (%.0f%%)   %d:%02d\ntown: %s, %.0f m beyond true place (target %.0f), moved %d times%s\nmusic: %s\ntrees: %d, %s (F4)\nquality: %s\nfps %d   %.2f million triangles   %d draws" % [
			run_seed, _rider.s, course.length, 100.0 * _rider.s / course.length,
			int(_rider.ride_time / 60.0), int(_rider.ride_time) % 60,
			"hidden" if town.hidden else "in view", town.extra, town.target_extra, town.moves,
			"  (true place, locked)" if town.locked else "", _music.description, _trees.count(), "imposters" if _trees.imposters else "full models",
			Quality.describe(), Engine.get_frames_per_second(), _drawn(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1.0e6,
			_drawn(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)])
	else:
		_hud.set_debug("")
	_take_shots()


## What the last frame drew, shadows included.
static func _drawn(what: RenderingServer.RenderingInfo) -> int:
	return RenderingServer.get_rendering_info(what)


## Options and F4 switch the distant trees over while riding.
func _on_settings_changed() -> void:
	if state != State.LOADING and is_instance_valid(_trees) and _trees.imposters != GameSettings.tree_imposters:
		_trees.show_imposters(GameSettings.tree_imposters)


## Sun shadows, glow, how far plants are drawn and how many clouds, as Quality has them now.
func _on_quality_changed() -> void:
	Quality.apply_light($Sun, ($WorldEnvironment as WorldEnvironment).environment)
	if is_instance_valid(_scenery):
		_scenery.set_reach(Quality.reach())
	if is_instance_valid(_clouds):
		_clouds.set_share(Quality.clouds())


## Test stills: puts the rider at each run fraction (the town where the trick would have
## it), renders a frame and saves it to --shots (default user://tour), then quits.
func _run_tour() -> void:
	var dir := _shots_dir if _shots_dir != "" else "user://tour"
	DirAccess.make_dir_recursive_absolute(dir)
	_rider.riding = false
	state = State.FINISHED
	_hud.hide_cards()
	for ti in _tour.size():
		var f := _tour[ti]
		_rider.s = clampf(f, 0.0, 1.0) * (course.length - 3.0)
		_rider.speed = 10.0
		_rider.mode = Rider.Mode.RIDE if is_nan(_tour_yaw[ti]) else Rider.Mode.OFF
		_camera.look_yaw = 0.0 if is_nan(_tour_yaw[ti]) else deg_to_rad(_tour_yaw[ti])
		_rider.step(0.0)
		_camera.snap()
		town._update_target(_rider.s, _rider.world_position())
		town.extra = town.target_extra
		town.position = town.true_origin + town.axis * town.extra
		for i in (4 if is_nan(_tour_yaw[ti]) else 30):
			_camera.follow(0.1)
			RenderingServer.global_shader_parameter_set("tunnel_dark", course.tunnel_ramp(_rider.s, 10.0))
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		_daylight.update(f)
		var path := "%s/tour_seed%d_%03d%s.png" % [dir, run_seed, int(f * 1000.0), "" if is_nan(_tour_yaw[ti]) else "_look%d" % int(_tour_yaw[ti])]
		get_viewport().get_texture().get_image().save_png(path)
		print("[Tour] %s  town %.0f m beyond its true place, %s; %.2f million triangles, %d draws" % [path, town.extra, "hidden" if town.is_hidden(_camera, _rider.s) else "IN VIEW",
			_drawn(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1.0e6, _drawn(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)])
	get_tree().quit()


## With --shots: save a screenshot `seconds` (game time) from now.
func _snap_later(label: String, seconds: float) -> void:
	if _shots_dir == "":
		return
	await get_tree().create_timer(seconds).timeout
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(_shots_dir)
	var path := "%s/seed%d_%s.png" % [_shots_dir, run_seed, label]
	get_viewport().get_texture().get_image().save_png(path)
	print("[Shots] ", path)


func _take_shots() -> void:
	if _shots_dir == "" or state != State.RIDING or _shot_marks.is_empty():
		return
	var p := _rider.s / course.length
	if p >= _shot_marks[0]:
		var mark: float = _shot_marks.pop_front()
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		DirAccess.make_dir_recursive_absolute(_shots_dir)
		var path := "%s/seed%d_%03d.png" % [_shots_dir, run_seed, int(mark * 1000.0)]
		img.save_png(path)
		print("[Shots] ", path)
