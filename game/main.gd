extends Node3D
## Builds a run from the seed and rides it.
##
## Command line (after `--`): --seed=N, --autoplay (ride at once, no menu),
## --fast=K (K times speed), --quit-on-finish, --shots=DIR (save screenshots along the
## ride, for testing), --offroad=F (autoplay steers off onto the grass at F of the way down,
## to test stepping off), --wide (start with the WIDE camera), --mountain=towering|long|steep.

## How the mountain is made taller (pick one in the menu too):
## LONG: start mountain_scale times higher, with a road that much longer (same steepness).
## STEEP: start mountain_scale times higher on the usual length of road.
## TOWERING: the usual road, starting a bit higher on the shoulder of a big mountain whose
## summit is mountain_scale times the usual start height.
enum Mountain { TOWERING, LONG, STEEP }
const MOUNTAIN_NAMES := ["Towering", "Long", "Steep"]

@export var seed := 2026
@export var mountain := Mountain.TOWERING
## How much higher than the original 430 m start (3 = about 1,300 m).
@export_range(1.0, 5.0, 0.1) var mountain_scale := 3.0
## Soft top speed: drag builds up as you near it, so you ease into it. Tucking runs a
## little past it.
@export_range(20.0, 200.0, 1.0) var top_speed_kmh := 70.0
## Your own models for the scenery (leave empty for the placeholders).
@export var props: PropSet
@export_range(5.0, 80.0) var sun_elevation := 36.0
## Degrees left (-) or right (+) of straight down the course.
@export_range(-180.0, 180.0) var sun_azimuth := -38.0

enum State { LOADING, MENU, RIDING, FINISHED }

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
var _built_seed := -1
var _built_mountain := -1
var _surf_near := 0.0
var _sea_coast: SeaCoast
var _blur_on := true
var _autoplay := false
var _quit_on_finish := false
var _shots_dir := ""
var _shot_marks: Array[float] = []
var _stage_ms := 0
var _tour: Array[float] = []
var _tour_yaw: Array[float] = []
var _look_drag := Vector2.ZERO
var _offroad := -1.0
var _wide := false


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="):
			seed = int(arg.get_slice("=", 1))
		elif arg == "--autoplay":
			_autoplay = true
		elif arg.begins_with("--fast="):
			Engine.time_scale = float(arg.get_slice("=", 1))
		elif arg.begins_with("--offroad="):
			_offroad = float(arg.get_slice("=", 1))
		elif arg.begins_with("--mountain="):
			var m: int = MOUNTAIN_NAMES.map(func(x: String) -> String: return x.to_lower()).find(arg.get_slice("=", 1).to_lower())
			if m >= 0:
				mountain = m as Mountain
		elif arg == "--wide":
			_wide = true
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
	_make_materials()
	_place_sun()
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
	add_child(_camera)
	_camera.current = true
	_hud = Hud.new()
	add_child(_hud)
	_hud.ride_requested.connect(_on_ride_requested)
	_hud.new_seed_requested.connect(func(): _on_ride_requested(randi() % 100000))
	_hud.mountain_selected.connect(func(m: int) -> void: mountain = m as Mountain)
	_audio = RideAudio.new()
	add_child(_audio)
	await _build(seed)
	if not _tour.is_empty():
		await _run_tour()
		return
	if _autoplay:
		_start_ride()
	else:
		state = State.MENU
		_hud.show_menu(seed, mountain)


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


func _shader_mat(path: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(path)
	m.set_shader_parameter("patch_noise", _noise_tex)
	return m


func _place_sun() -> void:
	var to_sun := Vector3(0, 0, -1).rotated(Vector3.UP, deg_to_rad(-sun_azimuth)) * cos(deg_to_rad(sun_elevation))
	to_sun.y = sin(deg_to_rad(sun_elevation))
	to_sun = to_sun.normalized()
	var sun := $Sun as DirectionalLight3D
	sun.global_transform = Transform3D(Basis.looking_at(-to_sun, Vector3.UP if absf(to_sun.y) < 0.99 else Vector3.FORWARD), Vector3.ZERO)
	RenderingServer.global_shader_parameter_set("sun_direction", to_sun)


# --- Building a run ----------------------------------------------------------------------

func _build(p_seed: int) -> void:
	state = State.LOADING
	seed = p_seed
	# Cover the screen while the world is built, so it is never seen going together.
	_hud.show_cover(true)
	_world.visible = false
	for c in _world.get_children():
		c.queue_free()
	await get_tree().process_frame
	var t0 := Time.get_ticks_msec()
	_stage_ms = t0
	_progress("Planning the road", 0, 1)
	course = Course.new()
	var base_len := 3600.0
	var base_h := 430.0
	match mountain:
		Mountain.LONG:
			course.length = base_len * mountain_scale
			course.start_elevation = base_h * mountain_scale
		Mountain.STEEP:
			course.length = base_len
			course.start_elevation = base_h * mountain_scale
		_:
			course.length = base_len
			course.start_elevation = base_h * lerpf(1.0, mountain_scale, 0.25)
	course.generate(seed)
	land = Land.new(course)
	land.ridge_height = 320.0 * lerpf(1.0, mountain_scale, 0.35)
	land.peak_height = maxf(base_h * mountain_scale, course.start_elevation + 380.0)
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
	road.name = "Road"
	road.road_material = _mats.road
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
	_world.add_child(scenery)
	scenery.build(course, field, land, road, props)
	_log("scenery placed")
	_progress("Building the town", 0, 1)
	await get_tree().process_frame
	town = Town.new()
	town.name = "Town"
	_world.add_child(town)
	town.build(course, field, _mats.terrain, _mats.toon, _mats.foliage, _mats.road, props)
	town.moved.connect(_on_town_moved)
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
	_mats.water.set_shader_parameter("coast_tex", _sea_coast.texture)
	var r := _sea_coast.rect
	_mats.water.set_shader_parameter("coast_rect", Vector4(r.position.x, r.position.y, r.size.x, r.size.y))
	var clouds := Clouds.new()
	clouds.material = _mats.cloud
	_world.add_child(clouds)
	clouds.build(seed, Vector3(mid.x, 0.0, mid.z), Vector3(0, 0, -1), maxf(course.start_elevation - 430.0, 0.0) * 0.8)
	_log("town and sky done")
	_rider.setup(course, _toon_shader)
	_rider.field = field
	_rider.top_speed = top_speed_kmh / 3.6
	_rider.coast_lead = 60.0
	_rider.coast = Course.along(town.coast_points(_rider.coast_lead), course.half_width)
	_camera.field = field
	if _wide:
		_camera.style = ChaseCamera.Style.WIDE
	_camera.snap()
	_world.visible = true
	# Let a couple of frames draw (and the camera settle) under the cover, then lift it.
	for i in 3:
		_camera.follow(0.1)
		await get_tree().process_frame
	_hud.show_cover(false)
	_built_seed = seed
	_built_mountain = mountain
	_hud.hide_loading()
	print("[Downhill] seed %d ready in %.1f s" % [seed, (Time.get_ticks_msec() - t0) / 1000.0])


func _progress(label: String, done: int, total: int) -> void:
	_hud.set_loading(label, done, total)


func _log(what: String) -> void:
	var now := Time.get_ticks_msec()
	print("[Downhill] %s (%.2f s)" % [what, (now - _stage_ms) / 1000.0])
	_stage_ms = now


# --- Riding ------------------------------------------------------------------------------

func _on_ride_requested(p_seed: int) -> void:
	if state == State.LOADING:
		return
	_hud.hide_cards()
	if p_seed != _built_seed or mountain != _built_mountain:
		await _build(p_seed)
	_start_ride()


func _start_ride() -> void:
	_rider.reset()
	town.reset()
	_camera.snap()
	_rider.riding = true
	state = State.RIDING
	_hud.hide_cards()


## The ride is done as you roll into the village: show the stats while you coast on.
func _on_arrived() -> void:
	var t := _rider.arrival_time
	print("[Downhill] arrived: %s mountain, ride %.1f s, arriving at %.0f km/h, top speed %.0f km/h, stepped off %d times, town moved %d times, hidden %.0f%% of the ride" % [
		MOUNTAIN_NAMES[mountain], t, _rider.speed * 3.6, _rider.top_speed_reached * 3.6, _rider.step_offs, town.moves, 100.0 * town.hidden_seconds / maxf(t, 0.001)])
	if _autoplay and _shots_dir == "" and not _quit_on_finish:
		return
	_snap_later("arrived", 6.0)
	_snap_later("coasting", 30.0)
	_hud.show_finish({
		"seconds": t, "seed": seed, "mountain": MOUNTAIN_NAMES[mountain],
		"top_kmh": _rider.top_speed_reached * 3.6, "km": course.length / 1000.0,
		"drop": course.start_elevation, "step_offs": _rider.step_offs,
	})


## Rolled to a stop on the seafront.
func _on_finished() -> void:
	state = State.FINISHED
	print("[Downhill] came to a stop on the seafront after %.0f m" % [_rider.s - _rider.coast_lead if _rider.coasting else 0.0])
	if _quit_on_finish:
		await get_tree().create_timer(0.5 * Engine.time_scale).timeout
		get_tree().quit()
		return
	if _autoplay and _shots_dir == "":
		await get_tree().create_timer(3.0 * Engine.time_scale).timeout
		_start_ride()
		return


func _on_town_moved(from_extra: float, to_extra: float) -> void:
	if (_hud.debug_visible or _quit_on_finish) and absf(to_extra - from_extra) > 25.0:
		print("[Town] moved while hidden at %.0f%%: %.0f m -> %.0f m beyond its true place" % [100.0 * _rider.s / course.length, from_extra, to_extra])


func _unhandled_input(event: InputEvent) -> void:
	# Looking around while off the board: drag with any mouse button, or a finger.
	if _rider != null and _rider.mode == Rider.Mode.OFF:
		if event is InputEventMouseMotion and event.button_mask != 0:
			_look_drag += event.relative * 0.005
		elif event is InputEventScreenDrag:
			_look_drag += event.relative * 0.006
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_F3:
			_hud.debug_visible = not _hud.debug_visible
		KEY_M:
			_audio.set_muted(not _audio.muted)
		KEY_B:
			_blur_on = not _blur_on
		KEY_C:
			_camera.style = ChaseCamera.Style.WIDE if _camera.style == ChaseCamera.Style.CLOSE else ChaseCamera.Style.CLOSE
			_hud.toast("Camera: %s" % ("wide in tight bends" if _camera.style == ChaseCamera.Style.WIDE else "close"))
		KEY_R:
			if state != State.LOADING:
				_on_ride_requested(seed)
		KEY_N:
			if state != State.LOADING:
				_on_ride_requested(randi() % 100000)
		KEY_ESCAPE:
			if state == State.RIDING:
				_rider.riding = false
				state = State.MENU
				_hud.show_menu(seed, mountain)


func _process(delta: float) -> void:
	if course == null or state == State.LOADING:
		return
	if state == State.RIDING:
		var lean := Input.get_axis("lean_left", "lean_right") + _hud.touch_lean
		var brake := Input.get_action_strength("brake") + _hud.touch_brake
		var push := Input.get_action_strength("push") + _hud.touch_push
		if _autoplay:
			lean = 0.0
			brake = 0.0
			push = 1.0 if _rider.speed < 3.0 and not _rider.coasting else 0.0
			if _offroad >= 0.0 and _rider.s > _offroad * course.length:
				lean = 1.0 # wander out onto the grass, then ride on as normal
				push = 0.0
			if _rider.mode == Rider.Mode.OFF:
				_offroad = -1.0
				push = 1.0 if _rider.off_time > 4.0 else 0.0
		if _rider.mode == Rider.Mode.OFF:
			# Off the board: lean keys and drags look around instead.
			_camera.look_yaw += lean * 1.4 * delta
			_camera.look_yaw += _look_drag.x
			_camera.look_pitch -= _look_drag.y
			lean = 0.0
		_look_drag = Vector2.ZERO
		_rider.input_lean = clampf(lean, -1.0, 1.0)
		_rider.input_brake = clampf(brake, 0.0, 1.0)
		_rider.input_push = clampf(push, 0.0, 1.0)
	else:
		_rider.input_lean = 0.0
		_rider.input_brake = 0.0
		_rider.input_push = 0.0
	# Small fixed steps keep the ride the same at any frame rate or --fast speed.
	var left := delta
	while left > 0.0:
		var dt := minf(left, 1.0 / 60.0)
		_rider.step(dt)
		left -= dt
	_camera.follow(delta)
	var ride_s := course.length if _rider.coasting else _rider.s
	var dark := course.tunnel_ramp(ride_s, 10.0)
	RenderingServer.global_shader_parameter_set("tunnel_dark", dark)
	if town:
		town.update(delta, _camera, ride_s, _rider.world_position())
		_mats.water.set_shader_parameter("town_offset", town.position)
		var inland := town.inland_distance(_camera.global_position)
		_surf_near = 1.0 - smoothstep(40.0, 600.0, inland)
	_audio.update(delta, _rider.speed if state == State.RIDING else 0.0, dark > 0.5)
	_audio.update_surf(delta, _surf_near)
	var blur := clampf((_rider.speed - 7.0) / 10.0, 0.0, 1.0) if _blur_on and state == State.RIDING else 0.0
	_hud.set_blur(blur)
	_hud.set_corner("%d km/h" % int(_rider.speed * 3.6) if state == State.RIDING else "")
	var hint := ""
	if state == State.RIDING and not _rider.coasting:
		if _rider.mode == Rider.Mode.OFF:
			hint = "Enjoy the view. Look around with A / D or drag. W hops back on."
		elif _rider.speed < 0.5:
			hint = "W to push off"
		elif _rider.on_grass > 0.3:
			hint = "On the grass: keep going out to stop and step off"
	_hud.set_hint(hint)
	if _hud.debug_visible:
		_hud.set_debug("seed %d   %.0f / %.0f m (%.0f%%)   %d:%02d\ntown: %s, %.0f m beyond true place (target %.0f), moved %d times%s\nfps %d" % [
			seed, _rider.s, course.length, 100.0 * _rider.s / course.length,
			int(_rider.ride_time) / 60, int(_rider.ride_time) % 60,
			"hidden" if town.hidden else "in view", town.extra, town.target_extra, town.moves,
			"  (true place, locked)" if town.locked else "", Engine.get_frames_per_second()])
	else:
		_hud.set_debug("")
	_take_shots()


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
		var path := "%s/tour_seed%d_%03d%s.png" % [dir, seed, int(f * 1000.0), "" if is_nan(_tour_yaw[ti]) else "_look%d" % int(_tour_yaw[ti])]
		get_viewport().get_texture().get_image().save_png(path)
		print("[Tour] %s  town %.0f m beyond its true place, %s" % [path, town.extra, "hidden" if town.is_hidden(_camera, _rider.s) else "IN VIEW"])
	get_tree().quit()


## With --shots: save a screenshot `seconds` (game time) from now.
func _snap_later(name: String, seconds: float) -> void:
	if _shots_dir == "":
		return
	await get_tree().create_timer(seconds).timeout
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(_shots_dir)
	var path := "%s/seed%d_%s.png" % [_shots_dir, seed, name]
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
		var path := "%s/seed%d_%03d.png" % [_shots_dir, seed, int(mark * 1000.0)]
		img.save_png(path)
		print("[Shots] ", path)
