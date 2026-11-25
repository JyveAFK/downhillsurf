class_name ChaseCamera
extends Camera3D
## Low chase camera: rides the road a few metres behind the rider at about head height,
## looks a little ahead, widens with speed and tilts slightly with the lean.

@export var distance := 5.2
@export var height := 1.45
@export var look_ahead := 9.0
@export var base_fov := 64.0
@export var speed_fov := 14.0

var rider: Rider
var _look := Vector3.ZERO
var _ready_once := false


func follow(delta: float) -> void:
	if rider == null or rider.course == null:
		return
	var c := rider.course
	var s := rider.s
	var back := maxf(s - distance, 0.0)
	var f := c.frame(back)
	var want := f.origin + f.basis.x * rider.lateral * 0.65 + Vector3(0, height, 0)
	var ahead := c.position(minf(s + look_ahead, c.length)) + c.right(s + look_ahead) * rider.lateral * 0.5
	var look := rider.world_position().lerp(ahead, 0.55) + Vector3(0, 0.75, 0)
	if not _ready_once:
		global_position = want
		_look = look
		_ready_once = true
	var k := 1.0 - exp(-delta * 7.0)
	global_position = global_position.lerp(want, k)
	# Never dip under the road surface behind (on crests).
	var floor_y := c.position(back).y + 0.8
	if global_position.y < floor_y:
		global_position.y = floor_y
	_look = _look.lerp(look, 1.0 - exp(-delta * 9.0))
	look_at(_look, Vector3.UP)
	rotate_object_local(Vector3.FORWARD, -rider.lean * 0.18)
	var t := clampf((rider.speed - 6.0) / 12.0, 0.0, 1.0)
	fov = lerpf(fov, base_fov + speed_fov * t, 1.0 - exp(-delta * 2.0))


func snap() -> void:
	_ready_once = false
