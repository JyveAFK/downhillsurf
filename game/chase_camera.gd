class_name ChaseCamera
extends Camera3D
## Low chase camera: rides the road a few metres behind the rider at about head height,
## looks a little ahead, widens with speed and tilts with the lean (eased in and out).
##
## Four styles, cycled with C: CLOSE stays low and right behind; WIDE pulls back, rises and
## swings to the outside of hairpins so you see the bend open up; VERY_CLOSE sits just behind
## the rider's shoulders, lower, with a fixed field of view; TIGHT rides low and right on the
## rider's heels, looking past them down the road (drifting a little wider in hairpins).
##
## The camera is carried along with the rider's movement before it is smoothed, so it keeps
## the same distance at any speed (the smoothing only softens the bumps and turns).
## When the rider steps off onto the grass, the camera orbits them, starting with a view back
## up the road (look around with A / D or the arrows, a mouse drag, or a touch drag).
##
## Past the finish the camera comes in close and slowly circles the rider's head, so the
## seaside, the town and the mountains behind all swing past. A drag (or A / D) turns it and
## pulls it up and back for a wider view; let go and it settles back into the slow circle.

enum Style { CLOSE, WIDE, VERY_CLOSE, TIGHT }

@export var distance := 5.2
@export var height := 1.45
@export var look_ahead := 9.0
@export var base_fov := 64.0
@export var speed_fov := 14.0
## How much of the rider's lean the camera rolls with.
@export var roll_share := 0.3
@export var style := Style.CLOSE
@export var very_close_distance := 3.0
@export var very_close_height := 1.2
@export var very_close_fov := 68.0
@export var tight_distance := 1.9
@export var tight_height := 1.3
@export var tight_fov := 74.0
@export_group("Ending")
## Seconds for one slow circle round the rider at the end.
@export var end_orbit_seconds := 60.0
## How far from the rider's head the end orbit sits (close: the rider fills about a third
## of the screen). Options sets it (End camera).
@export var end_distance := 4.5
@export var end_fov := 58.0
## Field of view, and head height above the rider's feet, for the closest end orbit (head
## and shoulders).
@export var end_close_fov := 44.0
@export var end_head_height := 1.52
## Soft background blur at the end (Options: Depth blur), stronger the closer the camera.
var depth_blur := true

var rider: Rider
var field: WorldField
var look_yaw := 0.0
var look_pitch := 0.0

var _look := Vector3.ZERO
var _last_want := Vector3.ZERO
var _last_look := Vector3.ZERO
var _ready_once := false
var _end_on := false
var _end_yaw := 0.0
var _end_pitch := 0.0
var _end_hold := 0.0
var _end_pivot := Vector3.ZERO
var _resync := false
var _roll := 0.0
var _roll_vel := 0.0
var _tight := 0.0
var _tight_side := 0.0


func follow(delta: float) -> void:
	if rider == null or rider.course == null:
		return
	if rider.has_arrived:
		_ending(delta)
		return
	if _end_on:
		_set_depth_blur(false, 0.0, 0.0)
	_end_on = false
	if rider.mode == Rider.Mode.OFF:
		_orbit(delta)
		return
	look_yaw = 0.0
	look_pitch = 0.0
	var c := rider.course
	var s := rider.s
	# How tight the road is just here and ahead (for the WIDE style).
	var k := 0.0
	var ks := 0.0
	for d in [0.0, 8.0, 16.0, 24.0]:
		var kk := c.curvature(s + d)
		if absf(kk) > absf(k):
			k = kk
		ks += kk
	var tight_target := 0.0
	if style == Style.WIDE:
		tight_target = smoothstep(1.0 / 50.0, 1.0 / 18.0, absf(k))
	elif style == Style.TIGHT:
		tight_target = smoothstep(1.0 / 30.0, 1.0 / 14.0, absf(k)) * 0.35 # just a little wider
	_tight = lerpf(_tight, tight_target, 1.0 - exp(-delta * 1.5))
	_tight_side = lerpf(_tight_side, -signf(ks), 1.0 - exp(-delta * 1.5))
	var close_in := style == Style.VERY_CLOSE
	var heels := style == Style.TIGHT
	var dist := (very_close_distance if close_in else (tight_distance if heels else distance)) + 3.5 * _tight
	var back := maxf(s - dist, 0.0)
	var f := c.frame(back)
	var h := very_close_height if close_in else (tight_height if heels else height)
	var follow_lat := 0.85 if close_in else (0.95 if heels else 0.65)
	var want := f.origin + f.basis.x * (rider.lateral * follow_lat + _tight_side * 2.5 * _tight) + Vector3(0, h + 2.2 * _tight, 0)
	var ahead_d := (look_ahead * 0.8 if close_in else (look_ahead * 2.2 if heels else look_ahead)) + 6.0 * _tight
	var ahead := c.position(minf(s + ahead_d, c.length)) + c.right(s + ahead_d) * rider.lateral * 0.5
	var look := rider.world_position().lerp(ahead, 0.5 if close_in else 0.55) + Vector3(0, 0.9 if close_in else 0.75, 0)
	if heels:
		# Low on the rider's heels, looking past them down the road: they fill the lower
		# middle of the screen, with the road and the view beyond.
		look = ahead + Vector3(0, 0.3, 0)
	if not _ready_once:
		global_position = want
		_look = look
		_last_want = want
		_last_look = look
		_ready_once = true
	if _resync:
		_last_want = want
		_last_look = look
		_resync = false
	# Move with the rider first (no lag however fast), then ease out what is left.
	var moved := want - _last_want
	if moved.length() < 30.0:
		global_position += moved
		_look += look - _last_look
	_last_want = want
	_last_look = look
	var kp := 1.0 - exp(-delta * 7.0)
	global_position = global_position.lerp(want, kp)
	# Never dip under the road surface behind (on crests).
	var floor_y := c.position(back).y + 0.8
	if global_position.y < floor_y:
		global_position.y = floor_y
	_look = _look.lerp(look, 1.0 - exp(-delta * 9.0))
	look_at(_look, Vector3.UP)
	# Roll with the lean through a soft spring: eases in, eases out, never snaps.
	var w := 3.5
	var left := delta
	while left > 0.0: # small steps, so the spring stays stable even at --fast speeds
		var dt := minf(left, 1.0 / 60.0)
		_roll_vel += (w * w * (rider.lean * roll_share - _roll) - 2.0 * w * _roll_vel) * dt
		_roll += _roll_vel * dt
		left -= dt
	rotate_object_local(Vector3.FORWARD, -_roll)
	var t := clampf((rider.speed - 6.0) / 14.0, 0.0, 1.0)
	var fov_target := very_close_fov if close_in else base_fov + speed_fov * t + 6.0 * _tight
	if heels:
		fov_target = tight_fov + speed_fov * 0.5 * t + 6.0 * _tight
	fov = lerpf(fov, fov_target, 1.0 - exp(-delta * 2.0))


func _orbit(delta: float) -> void:
	var c := rider.course
	var pivot := rider.body_position()
	var down := c.forward(rider.s)
	# Start downhill of the rider, looking back up the road; look_yaw swings round.
	var dir := down.rotated(Vector3.UP, look_yaw)
	var pitch := clampf(look_pitch, -0.3, 0.9)
	var want := pivot + dir * 5.5 * cos(pitch) + Vector3(0, 1.0 + 5.5 * sin(pitch), 0)
	if field != null:
		var ground := field.height_at(want.x, want.z) + 0.8
		want.y = maxf(want.y, ground)
	var look := pivot - dir * 25.0 + Vector3(0, 4.0 - pitch * 10.0, 0)
	global_position = global_position.lerp(want, 1.0 - exp(-delta * 3.0))
	_look = _look.lerp(look, 1.0 - exp(-delta * 3.0))
	look_at(_look, Vector3.UP)
	_resync = true # pick up smoothly from here when back on the board
	_roll = lerpf(_roll, 0.0, 1.0 - exp(-delta * 3.0))
	_roll_vel = 0.0
	fov = lerpf(fov, base_fov + 4.0, 1.0 - exp(-delta * 2.0))


## Turn the end orbit by a drag (radians across, radians up). Dragging up rises for a
## wider view.
func end_drag(amount: Vector2) -> void:
	_end_yaw += amount.x
	_end_pitch = clampf(_end_pitch - amount.y, -0.15, 1.1)
	_end_hold = 0.8


func _ending(delta: float) -> void:
	# How close in the end orbit is set: 0 at the usual framing, 1 at head and shoulders.
	var near_t := 1.0 - smoothstep(1.2, 3.6, end_distance)
	var face := maxf(end_head_height, rider.face_height())
	var head := rider.body_position() + Vector3(0, face - 1.24, 0)
	var pivot := (rider.body_position() + Vector3(0, 0.15, 0)).lerp(head, near_t)
	var fwd := rider.course.forward(rider.s)
	if not _end_on:
		# Pick up from where the chase camera is, so the switch is seamless.
		_end_on = true
		var off := global_position - pivot
		_end_yaw = atan2(off.x, off.z) - atan2(-fwd.x, -fwd.z)
		_end_pitch = 0.15
		_end_hold = 1.5
		_end_pivot = pivot
		_resync = true
	# Move with the rider first, then ease.
	global_position += pivot - _end_pivot
	_end_pivot = pivot
	if _end_hold > 0.0:
		_end_hold -= delta
	else:
		_end_yaw += TAU / end_orbit_seconds * delta
		_end_pitch = lerpf(_end_pitch, 0.12, 1.0 - exp(-delta * 0.8))
	var dist := end_distance + 9.0 * maxf(_end_pitch - 0.12, 0.0)
	var back := (-fwd).rotated(Vector3.UP, _end_yaw)
	var want := pivot + back * dist * cos(_end_pitch) + Vector3(0, dist * sin(_end_pitch) + 0.1, 0)
	var floor_y := rider.world_position().y + 0.5
	if field != null and not rider.coasting:
		# (On the seafront the village has its own, flat ground: the world's grid there is
		# the land the village is laid over, so it would lift the camera.)
		floor_y = maxf(floor_y, field.height_at(want.x, want.z) + 0.5)
	want.y = maxf(want.y, floor_y)
	global_position = global_position.lerp(want, 1.0 - exp(-delta * 2.5))
	# Look a little past the head, so the rider sits low in the frame with the view above
	# (close in: at the head itself, a portrait).
	var look := pivot + Vector3(0, lerpf(0.35, -0.08, near_t), 0)
	_look = _look.lerp(look, 1.0 - exp(-delta * 4.0))
	look_at(_look, Vector3.UP)
	_roll = lerpf(_roll, 0.0, 1.0 - exp(-delta * 3.0))
	_roll_vel = 0.0
	var rise := maxf(_end_pitch - 0.12, 0.0)
	fov = lerpf(fov, lerpf(end_fov, end_close_fov, near_t * (1.0 - clampf(rise * 2.0, 0.0, 1.0))) + 10.0 * rise, 1.0 - exp(-delta * 1.5))
	_set_depth_blur(depth_blur, global_position.distance_to(_look), near_t)


## Background blur: everything past the rider softens, more the closer the camera is.
func _set_depth_blur(on: bool, focus: float, near_t: float) -> void:
	var ca := attributes as CameraAttributesPractical
	if ca == null:
		if not on:
			return
		ca = CameraAttributesPractical.new()
		attributes = ca
	ca.dof_blur_far_enabled = on
	if not on:
		return
	ca.dof_blur_far_distance = focus + lerpf(3.0, 0.6, near_t)
	ca.dof_blur_far_transition = lerpf(25.0, 4.0, near_t)
	ca.dof_blur_amount = lerpf(0.05, 0.18, near_t)


func snap() -> void:
	_end_on = false
	_set_depth_blur(false, 0.0, 0.0)
	_ready_once = false
	_roll = 0.0
	_roll_vel = 0.0
	_tight = 0.0
