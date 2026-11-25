class_name ChaseCamera
extends Camera3D
## Low chase camera: rides the road a few metres behind the rider at about head height,
## looks a little ahead, widens with speed and tilts with the lean (eased in and out).
##
## Three styles, cycled with C: CLOSE stays low and right behind; WIDE pulls back, rises and
## swings to the outside of hairpins so you see the bend open up; VERY_CLOSE sits just behind
## the rider's shoulders, lower, with a fixed field of view.
##
## The camera is carried along with the rider's movement before it is smoothed, so it keeps
## the same distance at any speed (the smoothing only softens the bumps and turns).
## When the rider steps off onto the grass, the camera orbits them, starting with a view back
## up the road (look around with A / D or the arrows, a mouse drag, or a touch drag).

enum Style { CLOSE, WIDE, VERY_CLOSE }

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

var rider: Rider
var field: WorldField
var look_yaw := 0.0
var look_pitch := 0.0

var _look := Vector3.ZERO
var _last_want := Vector3.ZERO
var _last_look := Vector3.ZERO
var _ready_once := false
var _resync := false
var _roll := 0.0
var _roll_vel := 0.0
var _tight := 0.0
var _tight_side := 0.0


func follow(delta: float) -> void:
	if rider == null or rider.course == null:
		return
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
	var tight_target := smoothstep(1.0 / 50.0, 1.0 / 18.0, absf(k)) if style == Style.WIDE else 0.0
	_tight = lerpf(_tight, tight_target, 1.0 - exp(-delta * 1.5))
	_tight_side = lerpf(_tight_side, -signf(ks), 1.0 - exp(-delta * 1.5))
	var close_in := style == Style.VERY_CLOSE
	var dist := (very_close_distance if close_in else distance) + 3.5 * _tight
	var back := maxf(s - dist, 0.0)
	var f := c.frame(back)
	var h := very_close_height if close_in else height
	var want := f.origin + f.basis.x * (rider.lateral * (0.85 if close_in else 0.65) + _tight_side * 2.5 * _tight) + Vector3(0, h + 2.2 * _tight, 0)
	var ahead_d := (look_ahead * 0.8 if close_in else look_ahead) + 6.0 * _tight
	var ahead := c.position(minf(s + ahead_d, c.length)) + c.right(s + ahead_d) * rider.lateral * 0.5
	var look := rider.world_position().lerp(ahead, 0.5 if close_in else 0.55) + Vector3(0, 0.9 if close_in else 0.75, 0)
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


func snap() -> void:
	_ready_once = false
	_roll = 0.0
	_roll_vel = 0.0
	_tight = 0.0
