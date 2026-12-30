class_name Rider
extends Node3D
## The rider and the board: a simple ride along the road, not a full physics body.
##
## Speed comes from the slope (gravity), less air drag and rolling resistance, less the
## brake. Steering is leaning: the lean angle sets a sideways pull (g * tan(lean)) that
## has to match the bend's pull (speed^2 * curvature) to hold a line. `assist` leans into
## bends by itself (and eases off a little before tight ones), so letting go of the
## controls still rides the road; the player's lean moves the line across the road.
##
## Past the white edge line the grass drags at the board, more the further out you go. Come
## to a stop out there and the rider steps off onto the grass to enjoy the view; W hops back
## on and pushes off. W also pushes when slow, and tucks (less drag) when moving.
##
## Through the finish at the start of the last straight the ride is done (`arrived`). From
## there the rider keeps to the middle of the path by themselves: W still pushes and S still
## brakes, but there is no tuck and no steering. At the end of the main road they switch onto
## the seafront road (`coast`) and roll on through the village. When they come to a stop, or
## the road runs out, they step off to enjoy the view (`finished`, then `celebrate` on the
## model), and stay off: the ride is over.

signal arrived
signal finished
signal stepped_off
signal hopped_on

enum Mode { RIDE, OFF }

@export var assist := 0.85
## Rolling never drops below this on its own (only braking or the grass stop you).
@export var min_speed := 2.0
@export var max_speed := 40.0
## Soft top speed in m/s: air drag builds up steeply as you near it (Main sets this from
## its top_speed_kmh). Tucking lets you run a little past it.
@export var top_speed := 19.4
const DRAG := 0.0055
@export var drag := DRAG
## Drag multiplier while tucked.
@export var tuck_drag := 0.5
@export var rolling := 0.12
@export var brake_power := 3.8
@export var push_power := 2.2
## Below this speed W pushes; above it W tucks.
@export var push_speed := 5.5
@export var max_lean := 0.78
## How fast the lean follows (higher is snappier). The lean is a spring, so it eases in and out.
@export var lean_response := 6.0
## How far onto the grass the board can run, past the asphalt edge.
@export var grass_reach := 2.0
## Drifting (hold the drift key): the board slides, turned into the bend, and grips less, so
## a careful lean holds a gentle slide. A little on a dry road, much more on ice
## (Course.ice_at). Slide angle (radians) at full drift, dry and on ice:
@export var drift_slip_dry := 0.14
@export var drift_slip_ice := 0.55
## Share of the lean's grip kept while drifting, dry and on ice.
@export var drift_grip_dry := 0.85
@export var drift_grip_ice := 0.6
## Speed scrubbed off by a full slide (m/s^2), dry and on ice.
@export var drift_scrub_dry := 0.6
@export var drift_scrub_ice := 0.35

var course: Course
## The seafront road to coast along after the ride (null: just stop at the end).
var coast: Course
## Metres of the main road's end that `coast` starts with (it overlaps, for a seamless switch).
var coast_lead := 0.0
var coasting := false
## Moves the wind that hair and such ripple in (the player's rider; friends don't).
var sets_wind := true
## Where on `coast` the ride comes to a stop (the end square), or -1 to roll on until you
## stop by yourself.
var end_stop_s := -1.0
var stop_s := -1.0 # end_stop_s until you have stopped there; then hopping on rolls on
## How gently it slows into the stop (m/s^2).
@export var stop_decel := 0.55
## Braking lets you turn tighter: extra lean (radians) and steering at full brake.
@export var brake_carve_lean := 0.22
@export var brake_carve_steer := 0.6
## True once past the finish (the start of the last straight).
var has_arrived := false
## True once the rider has rolled to a stop after the finish (and stepped off).
var ended := false
var field: WorldField
var top_speed_reached := 0.0 ## m/s, this ride
var step_offs := 0
var grass_time := 0.0 ## Seconds spent past the edge line, this ride.
var arrival_time := 0.0
var rails := PackedByteArray() ## From Road: per 2 m, bit 1 = rail on the left, bit 2 = right.
var mode := Mode.RIDE
var s := 0.0 ## Distance along the road.
var lateral := 0.0 ## Metres right of the centre line.
var speed := 6.0
var lean := 0.0 ## Radians, + to the right.
var input_lean := 0.0
var input_brake := 0.0
var input_push := 0.0
var input_drift := 0.0
## 0..1: how far into a drift the board is (eases in and out with the key).
var drift := 0.0
## Radians the board is turned off its line of travel by the slide (+ right).
var slip := 0.0
## How icy the road is under the board now (0..1).
var ice := 0.0
var riding := false
var ride_time := 0.0
var tucked := false
var pushing := false
var off_time := 0.0
var on_grass := 0.0 ## Metres past the white edge line (0 on the road).
## How rough the ride is: 0 on the road, up to 1 rolling well out on the grass at speed
## (drives the judder, the spray, the crunch and the dial's jitter).
var rough := 0.0
## Metres the board and rider jump up and down on rough ground, at full `rough`.
@export var judder_height := 0.014
var _sprays: Array[OffroadSpray] = []
var _ice_sprays: Array[OffroadSpray] = []
var _rough_rng := RandomNumberGenerator.new()

var _lat_speed := 0.0
var _lean_vel := 0.0
var _yaw := 0.0
var _rejoin := 0.0
var _edge_time := 0.0
var _push_phase := 0.0
var _push_was := false
var _main: Course
var _stopped_for := 0.0
var _lean_node: Node3D
var _model: RiderModel
var _blob: BlobShadow
var _board: Node3D
var _wind := 0.0


## `props` may be null; its rider_model and board scenes are used when set.
func setup(p_course: Course, props: PropSet = null) -> void:
	_main = p_course
	course = p_course
	if _lean_node == null:
		_build_model(props)
	reset()


func reset() -> void:
	course = _main
	coasting = false
	has_arrived = false
	ended = false
	stop_s = end_stop_s
	top_speed_reached = 0.0
	step_offs = 0
	grass_time = 0.0
	arrival_time = 0.0
	_stopped_for = 0.0
	s = 6.0
	lateral = course.half_width * 0.35
	speed = 6.0
	lean = 0.0
	_lean_vel = 0.0
	_lat_speed = 0.0
	_yaw = 0.0
	drift = 0.0
	slip = 0.0
	ice = 0.0
	ride_time = 0.0
	riding = false
	mode = Mode.RIDE
	tucked = false
	pushing = false
	on_grass = 0.0
	_place()


func step(delta: float) -> void:
	if riding:
		ride_time += delta
		if mode == Mode.RIDE:
			_physics(delta)
		else:
			_off(delta)
	_place()


## Strongest curvature over the next stretch of road (for easing off before hairpins).
func _curvature_ahead(from: float, to: float) -> float:
	var k := 0.0
	var d := from
	while d <= to:
		k = maxf(k, absf(course.curvature(s + d)))
		d += 4.0
	return k


func _physics(delta: float) -> void:
	var end_zone := course.length - 30.0
	var stop_at_end := coast == null and not coasting
	var g := 9.81
	var hw := course.half_width
	# W: push when slow, tuck when rolling (with a little overlap so it doesn't flicker).
	var w := input_push > 0.1
	if w and not has_arrived: # no tucking after the finish
		if tucked:
			tucked = speed > push_speed - 0.8
		else:
			tucked = speed > push_speed
	else:
		tucked = false
	pushing = w and not tucked
	if pushing and not _push_was:
		_push_phase = 0.0
	_push_was = pushing
	var grade := course.grade(s)
	var acc := -g * grade - drag * (tuck_drag if tucked else 1.0) * speed * speed
	# Soft top speed: past 80% of it the air drags much harder (a bit later when tucked).
	var top := top_speed * (1.12 if tucked else 1.0)
	var over_top := maxf(speed - 0.8 * top, 0.0)
	acc -= 0.6 * over_top * over_top
	if speed > 0.05:
		acc -= rolling * (0.4 if coasting else 1.0) # the smooth seafront road rolls on and on
	if pushing:
		_push_phase += delta / 0.85
		# Each push: a strong kick, then the foot comes back.
		acc += push_power * (1.4 if fmod(_push_phase, 1.0) < 0.45 else 0.3)
	var brake := input_brake
	# Assist eases off a little before tight bends (not all the way: take them too fast and
	# you run wide onto the grass, which slows you).
	var k_ahead := _curvature_ahead(6.0, 40.0)
	if k_ahead > 0.002 and input_brake < 0.05 and not tucked:
		var held := 1.0 - drift * (1.0 - lerpf(drift_grip_dry, drift_grip_ice, ice)) # less grip in a drift
		var v_safe := sqrt(g * tan(max_lean * 0.9) * held / k_ahead)
		# Narrower paths leave less room to run wide, so ease off more.
		var over := speed - v_safe * lerpf(0.8, 1.1, clampf((hw - 1.3) / 2.3, 0.0, 1.0))
		if over > 0.0:
			brake = maxf(brake, clampf(over / 5.0, 0.0, 1.0) * 0.6 * assist)
	if stop_at_end and s > end_zone:
		brake = maxf(brake, 0.6)
	if coasting and has_arrived and stop_s > 0.0 and not ended:
		# Roll gently into the end square and come to rest in the middle of it.
		var d := stop_s - s
		var v_want := sqrt(2.0 * stop_decel * maxf(d, 0.0))
		if speed > v_want + 0.1:
			brake = maxf(brake, clampf((speed - v_want) * 0.5, 0.05, 1.0) * (0.4 if d > 2.0 else 1.0))
		elif input_brake < 0.05 and speed < minf(v_want, 2.2):
			acc += 0.8 # a little roll, so you don't stop short of it
	# Brakes strong enough to hold you even on the steepest stretch.
	acc -= (brake_power + 0.8 * g * maxf(-grade, 0.0)) * brake
	# The grass past the white line drags, more the further out.
	on_grass = maxf(absf(lateral) - (hw - 0.25), 0.0)
	if on_grass > 0.0:
		grass_time += delta
	if _rejoin > 0.0:
		# Just hopped back on: roll back over the grass to the road without bogging down.
		_rejoin = maxf(_rejoin - delta, 0.0) if on_grass > 0.0 else 0.0
		acc -= 0.3 * on_grass
	elif on_grass > 0.0 and speed > 0.0:
		acc -= 1.2 + 3.2 * on_grass
	# Drifting: the slide scrubs off a little speed (more on a dry road, which bites).
	ice = 0.0 if coasting else course.ice_at(s)
	var want := input_drift if (not has_arrived and speed > 4.0 and on_grass <= 0.0 and mode == Mode.RIDE) else 0.0
	drift = move_toward(drift, want, delta * (3.0 if want > drift else 2.0))
	var slide := lerpf(0.3, 1.0, ice) # how much the drift does here
	acc -= lerpf(drift_scrub_dry, drift_scrub_ice, ice) * drift * clampf(speed / 10.0, 0.0, 1.0)
	speed += acc * delta
	if speed > 0.3 and brake < 0.05 and on_grass <= 0.0 and not has_arrived:
		speed = maxf(speed, min_speed)
	speed = clampf(speed, 0.0, minf(max_speed, top * 1.1))
	top_speed_reached = maxf(top_speed_reached, speed)
	# Leaning: a spring towards the target, so it eases in and out of every bend.
	var k := course.curvature(s + speed * 0.3)
	# While drifting the board grips less, so holding the line takes a deeper lean.
	var grip := 1.0 - drift * (1.0 - lerpf(drift_grip_dry, drift_grip_ice, ice))
	var need := atan(speed * speed * k / (g * grip))
	# On narrower paths the assist leans more fully into bends (less room to run wide).
	var helped := lerpf(assist, maxf(assist, 0.97), clampf((3.6 - hw) / 2.3, 0.0, 1.0))
	var steer := 0.0 if has_arrived else input_lean # after the finish the path steers
	if has_arrived:
		helped = 1.0
	# Braking: dig the edges in and carve, so you can turn tighter (and hold the inside of a
	# hairpin) while you scrub speed.
	var carve := 0.0 if has_arrived else clampf(input_brake, 0.0, 1.0) * clampf(speed / 4.0, 0.0, 1.0)
	var lean_max := max_lean + brake_carve_lean * carve + 0.12 * drift
	var target := clampf(need * maxf(helped, lerpf(helped, 1.0, carve)) + steer * lean_max * 0.8 * (1.0 + brake_carve_steer * carve + 0.35 * drift), -lean_max, lean_max)
	var wl := lean_response * (1.0 + 0.4 * carve)
	_lean_vel += (wl * wl * (target - lean) - 2.0 * wl * _lean_vel) * delta
	lean = clampf(lean + _lean_vel * delta, -lean_max, lean_max)
	var pull := g * tan(lean) * grip - speed * speed * course.curvature(s)
	if on_grass <= 0.0:
		# Drift gently back towards the middle (more firmly on narrow paths).
		pull -= lateral * 0.25 * clampf(3.6 / hw, 1.0, 3.0) * (1.0 - absf(steer))
		if has_arrived:
			pull -= lateral * 1.2 + _lat_speed * 0.8 # settle onto the middle of the path
	elif _rejoin > 0.0:
		pull -= signf(lateral) * 2.5
	_lat_speed += pull * delta
	_lat_speed *= exp(-delta * (1.6 + 1.4 * carve) * (1.0 - 0.55 * drift * slide)) # carving grips: less sliding wide; drifting slides
	# The board turns into the bend as it slides.
	var slip_want := drift * lerpf(drift_slip_dry, drift_slip_ice, ice) * clampf(lean / max_lean, -1.0, 1.0) * clampf(speed / 10.0, 0.0, 1.0)
	slip = lerpf(slip, slip_want, 1.0 - exp(-delta * 3.5))
	if speed < 0.2:
		_lat_speed *= exp(-delta * 6.0)
	lateral += _lat_speed * delta
	var side := signf(lateral) if lateral != 0.0 else 1.0
	var limit := hw + grass_reach
	var r := rails[clampi(int(s / 2.0), 0, rails.size() - 1)] if not rails.is_empty() and not coasting else 0
	if (side < 0.0 and (r & 1) != 0) or (side > 0.0 and (r & 2) != 0):
		limit = hw + 0.45 # the guardrail
	if course.tunnel_ramp(s, Road.PORTAL_OUT + Road.PORTAL_WINGS + 0.5) > 0.0:
		limit = hw + 0.8 # the tunnel wall
	if absf(lateral) > limit:
		lateral = side * limit
		_lat_speed = -side * 0.2
		speed = maxf(speed - 2.0 * delta, 0.0)
	s += speed * delta
	# Stopped out on the grass: step off and enjoy the view.
	if on_grass > 0.5 and speed < 0.25 and not has_arrived and _rejoin <= 0.0:
		_edge_time += delta
		if _edge_time > 0.5:
			mode = Mode.OFF
			off_time = 0.0
			speed = 0.0
			_lat_speed = 0.0
			step_offs += 1
			stepped_off.emit()
	else:
		_edge_time = 0.0
	if not has_arrived and not coasting and s >= course.finish_s():
		# Through the finish: the ride is done. Roll on down the last straight.
		has_arrived = true
		arrival_time = ride_time
		arrived.emit()
	if not coasting and coast != null and s >= course.length - 2.0:
		# Carry on along the seafront through the village.
		s = s - (course.length - coast_lead)
		course = coast
		coasting = true
		return
	_stopped_for = _stopped_for + delta if speed < 0.3 else 0.0
	if s >= course.length - 2.0 or (stop_at_end and s > end_zone and speed < 0.3) or (has_arrived and _stopped_for > 0.8):
		# Rolled to a stop (or out of road): step off and enjoy the view.
		s = minf(s, course.length - 2.0)
		speed = 0.0
		_lat_speed = 0.0
		if not has_arrived:
			has_arrived = true
			arrival_time = ride_time
			arrived.emit()
		mode = Mode.OFF
		off_time = 0.0
		_stopped_for = 0.0
		stop_s = -1.0
		if not ended:
			ended = true
			finished.emit()


func _off(delta: float) -> void:
	off_time += delta
	lean = lerpf(lean, 0.0, 1.0 - exp(-delta * 4.0))
	# Once you have stopped at the end, that's the end: stay off and take in the view.
	if input_push > 0.1 and off_time > 0.4 and not ended:
		# Hop back on and push off, back towards the road.
		mode = Mode.RIDE
		speed = maxf(speed, 2.5)
		_lat_speed = -signf(lateral) * 1.2
		_edge_time = 0.0
		_rejoin = 4.0
		pushing = true
		_push_phase = 0.0
		hopped_on.emit()


func _place() -> void:
	var f := course.frame(s)
	var yaw_target := atan2(_lat_speed, maxf(speed, 1.5))
	_yaw = lerpf(_yaw, yaw_target, 0.25)
	if mode != Mode.RIDE:
		slip = lerpf(slip, 0.0, 0.2)
	var b := f.basis * Basis(Vector3.UP, -_yaw - slip)
	var origin := f.origin + f.basis.x * lateral + f.basis.y * 0.04
	# Past the asphalt the board runs down the road's sloping edge onto the ground.
	var out := absf(lateral) - (course.half_width + 0.35)
	if out > 0.0:
		var y := origin.y - Road.VERGE_DROP * clampf(out / Road.VERGE_WIDTH, 0.0, 1.0)
		if field != null:
			y = maxf(y, field.height_at(origin.x, origin.z) + 0.02)
		origin.y = minf(origin.y, y)
	var grass := clampf(on_grass / 0.6, 0.0, 1.0) if mode == Mode.RIDE and not has_arrived else 0.0
	rough = grass * clampf(speed / 4.0, 0.0, 1.0)
	if rough > 0.0:
		origin.y += _rough_rng.randf() * judder_height * rough
	for sp in _sprays:
		sp.set_strength(rough)
	var icy_spray := drift * clampf(speed / 8.0, 0.0, 1.0) * lerpf(0.35, 1.0, ice) if mode == Mode.RIDE else 0.0
	for sp in _ice_sprays:
		sp.set_strength(icy_spray)
	global_transform = Transform3D(b, origin)
	if _lean_node == null:
		return
	_lean_node.rotation = Vector3(0.0, 0.0, -lean)
	if _board != null:
		_board.set("speed", speed)
		_board.set("lean", lean)
	if sets_wind:
		_blow()
	if mode == Mode.OFF:
		# Standing on the ground beside the board (it may be a little lower or higher),
		# looking back up the road.
		var side := signf(lateral) if lateral != 0.0 else 1.0
		var ground := _ground_at(Vector3(side * 1.0, 0.0, 0.4), f)
		_model.position = Vector3(side * 1.0, ground, 0.4)
		_model.rotation = Vector3(0.0, PI - side * 0.7, 0.0)
		_blob.position = _model.position + Vector3(0.0, 0.04, 0.0)
	else:
		_model.position = Vector3(0.0, DECK_HEIGHT, 0.0)
		_model.rotation = Vector3.ZERO
		_blob.position = Vector3(sin(lean) * 0.35, 0.0, 0.05) # under them as they lean
	if mode == Mode.OFF:
		_model.deck = Transform3D.IDENTITY
	else:
		# The rider leans further than the deck tilts.
		var level := Transform3D(Basis.IDENTITY, _model.position)
		_model.deck = (_lean_node.transform * level).affine_inverse() * (_board as Board).deck_shift() * level
	_model.lean = lean / max_lean
	_model.speed = speed
	_model.tuck = 1.0 if tucked else 0.0
	_model.brake = input_brake
	_model.push = 1.0 if pushing else 0.0
	_model.push_phase = fmod(_push_phase, 1.0)
	_model.off = mode == Mode.OFF
	_model.ending = has_arrived
	_model.off_time = off_time


## How far the ground is above (or below) `spot`, a place beside the board in its own space.
## `f` is the road's frame here.
func _ground_at(spot: Vector3, f: Transform3D) -> float:
	var at := global_transform * spot
	var from_road := at - f.origin
	var out := absf(from_road.dot(f.basis.x)) - (course.half_width + 0.35)
	# The road's own surface, then its sloping edge.
	var ground := -from_road.dot(f.basis.y) - Road.VERGE_DROP * clampf(out / Road.VERGE_WIDTH, 0.0, 1.0)
	# The hills count only past the asphalt, and not on the seafront: the road there is not cut
	# into the WorldField, which has the lower land under it.
	if out > 0.0 and field != null and not coasting:
		ground = maxf(ground, field.height_at(at.x, at.z) - at.y)
	return clampf(ground, -0.6, 0.4)


## The riding wind, for hair (shaders/hair_ripple.gdshader) and anything else that wants it:
## the direction it blows (world space) and its strength from the speed.
func _blow() -> void:
	var wind_dir := global_transform.basis.z # blowing back along the board (its nose is -Z)
	var gust := clampf(speed / 18.0, 0.0, 1.0) if mode == Mode.RIDE else 0.0
	_wind = lerpf(_wind, gust, 0.1)
	RenderingServer.global_shader_parameter_set("rider_wind", Vector4(wind_dir.x, wind_dir.y, wind_dir.z, _wind))


func world_position() -> Vector3:
	return global_transform.origin


## Where the rider's head is (for the camera to look at, on or off the board).
func body_position() -> Vector3:
	if _model == null:
		return world_position()
	return _model.global_position + Vector3(0, 1.24, 0)


## How high a rigged character's face is above their feet, 0 for any other rider.
func face_height() -> float:
	return _model.face_height() if _model != null else 0.0


# --- Model -------------------------------------------------------------------------------

const DECK_HEIGHT := 0.13


func _build_model(props: PropSet) -> void:
	_lean_node = Node3D.new()
	_lean_node.name = "Lean"
	add_child(_lean_node)
	var board_scene: PackedScene = props.board if props != null and props.board != null else load("res://game/board.tscn")
	_board = board_scene.instantiate()
	if not _board is Board:
		# A plain scene: wrap it, so its Deck tilts and its wheels spin.
		var holder := Board.new()
		holder.add_child(_board)
		_board = holder
	# The board stays level on the road (only its deck tilts); the rider leans.
	add_child(_board)
	_blob = BlobShadow.create(Vector2(1.0, 1.7))
	add_child(_blob)
	_sprays.clear()
	for x: float in [-0.13, 0.13]:
		var sp := OffroadSpray.new()
		sp.position = Vector3(x, 0.04, 0.34) # behind the back wheels
		add_child(sp)
		_sprays.append(sp)
	_ice_sprays.clear()
	for z: float in [-0.3, 0.3]:
		var sp := OffroadSpray.new()
		sp.make_icy()
		sp.position = Vector3(0.0, 0.04, z) # under the wheels, front and back
		add_child(sp)
		_ice_sprays.append(sp)
	var rider_scene: PackedScene = props.rider_model if props != null and props.rider_model != null else load("res://game/rider_model.tscn")
	var m := rider_scene.instantiate()
	if m is RiderModel:
		_model = m
	else:
		# A plain scene without the script: wrap it, so its AnimationPlayer is still driven.
		_model = RiderModel.new()
		_model.add_child(m)
	_lean_node.add_child(_model)
