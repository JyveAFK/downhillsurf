class_name FriendRider
extends Rider
## A friend riding along. It is a Rider like the player's own, riding by the same rules on the
## same road, with the controls the friend was last known to hold. So it leans into a bend, and
## eases off before a tight one, just where the friend does, without waiting to hear of it.
##
## News of them is always a little old. When some comes (hear()), the friend is put where they
## were then and ridden on by the rules to this moment. What is left of the difference from where
## they were shown is eased away, so a wrong guess is a small slide and not a jump.
##
## FriendRiders makes these.

## Bytes in a note (see pack).
const NOTE_SIZE := 26
## A wrong guess is eased away to about a third in this time (s).
const EASE := 0.15
## Further off than this it just goes there (m).
const JUMP := 25.0
## News older than this isn't ridden on any further (s).
const MOST_AHEAD := 1.5
## Without news: slows down after the first of these, and is gone after the second (s).
const SLOW_AFTER := 1.2
const GONE_AFTER := 4.0
## Nearer than this to the camera the friend is hidden, so as not to fill the screen (m).
const TOO_NEAR := 0.9
const NAME_FAR := 700.0

enum Flag { COASTING = 1, ARRIVED = 2, ENDED = 4, OFF = 8, PAUSED = 16, TUCKED = 32, RIDING = 64, PUSHING = 128 }

var friend_name := "":
	set(v):
		friend_name = v
		_name_it()
## How far the viewer's own town is from its true place now: a friend who rides in the village is
## shown in the village as the viewer sees it.
var town_shift := Vector3.ZERO
## How far off the last guess was (m along the road, m across), for the checks.
var missed := Vector2.ZERO

var _paused := false
var _heard_at := -INF
var _off_s := 0.0 # where they are shown, less where they are ridden
var _off_lateral := 0.0
var _off_lean := 0.0
var _label: Label3D


## A Rider as it is now, for a note.
static func pack(r: Rider, paused: bool) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(NOTE_SIZE)
	var flags := 0
	for f: Array in [[r.coasting, Flag.COASTING], [r.has_arrived, Flag.ARRIVED], [r.ended, Flag.ENDED], [r.mode == Mode.OFF, Flag.OFF],
			[paused, Flag.PAUSED], [r.tucked, Flag.TUCKED], [r.riding, Flag.RIDING], [r.pushing, Flag.PUSHING]]:
		if f[0]:
			flags |= int(f[1])
	out.encode_u8(0, flags)
	out.encode_float(1, r.s)
	out.encode_s16(5, _short(r.lateral, 1000.0))
	out.encode_u16(7, clampi(roundi(r.speed * 500.0), 0, 65535))
	out.encode_s16(9, _short(r.lean, 10000.0))
	out.encode_s16(11, _short(r._lat_speed, 1000.0))
	out.encode_s16(13, _short(r._lean_vel, 1000.0))
	out.encode_s8(15, roundi(clampf(r.input_lean, -1.0, 1.0) * 127.0))
	out.encode_u8(16, roundi(clampf(r.input_brake, 0.0, 1.0) * 255.0))
	out.encode_u8(17, roundi(clampf(r.input_push, 0.0, 1.0) * 255.0))
	out.encode_u8(18, roundi(clampf(r.input_drift, 0.0, 1.0) * 255.0))
	out.encode_u8(19, roundi(clampf(r.drift, 0.0, 1.0) * 255.0))
	out.encode_u8(20, roundi(fposmod(r._push_phase, 1.0) * 255.0))
	out.encode_u16(21, clampi(roundi(r.off_time * 50.0), 0, 65535))
	out.encode_u8(23, clampi(roundi(r._rejoin * 50.0), 0, 255))
	out.encode_s16(24, _short(r.stop_s, 20.0))
	return out


static func _short(v: float, times: float) -> int:
	return clampi(roundi(v * times), -32767, 32767)


## Makes them ride as `player` does: the same road, speeds and models.
func be_like(player: Rider, props: PropSet) -> void:
	sets_wind = false
	coast = player.coast
	coast_lead = player.coast_lead
	field = player.field
	rails = player.rails
	top_speed = player.top_speed
	drag = player.drag
	_label = Label3D.new()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.fixed_size = true
	_label.pixel_size = 0.0011
	_label.font_size = 34
	_label.outline_size = 10
	_label.shaded = false
	_label.double_sided = false
	setup(player._main, props)
	add_child(_label)
	_name_it()
	visible = false


func set_colour(c: Color) -> void:
	_label.modulate = c.lightened(0.45)
	_model.tint(c)


func _name_it() -> void:
	if _label != null:
		_label.text = friend_name + ("  II" if _paused else "") # (a sign, not a word)


## Seen somewhere already.
func is_known() -> bool:
	return _heard_at > -INF


## Metres down the whole way, the seafront included.
func whole_s() -> float:
	return _main.length - coast_lead + s if coasting else s


## A note of them, taken `age` seconds ago.
func hear(bytes: PackedByteArray, age: float) -> void:
	var fresh := not is_known() or Friends.now() - _heard_at > GONE_AFTER
	var was_s := whole_s() + _off_s
	var was_lateral := lateral + _off_lateral
	var was_lean := lean + _off_lean
	var was_paused := _paused
	_heard_at = Friends.now()
	_unpack(bytes)
	if not _paused:
		_ride(clampf(age, 0.0, MOST_AHEAD))
	missed = Vector2(was_s - whole_s(), was_lateral - lateral)
	if fresh:
		missed = Vector2.ZERO
	if fresh or absf(missed.x) > JUMP:
		_off_s = 0.0
		_off_lateral = 0.0
		_off_lean = 0.0
	else:
		_off_s = missed.x
		_off_lateral = missed.y
		_off_lean = was_lean - lean
	if was_paused != _paused:
		_name_it()


func _unpack(b: PackedByteArray) -> void:
	var flags := b.decode_u8(0)
	coasting = flags & Flag.COASTING != 0 and coast != null
	course = coast if coasting else _main
	has_arrived = flags & Flag.ARRIVED != 0
	ended = flags & Flag.ENDED != 0
	mode = Mode.OFF if flags & Flag.OFF != 0 else Mode.RIDE
	_paused = flags & Flag.PAUSED != 0
	tucked = flags & Flag.TUCKED != 0
	riding = flags & Flag.RIDING != 0
	pushing = flags & Flag.PUSHING != 0
	_push_was = pushing
	var at := b.decode_float(1)
	s = clampf(at, 0.0, course.length - 2.0) if is_finite(at) else 0.0
	lateral = clampf(b.decode_s16(5) / 1000.0, -8.0, 8.0)
	speed = minf(b.decode_u16(7) / 500.0, max_speed)
	lean = b.decode_s16(9) / 10000.0
	_lat_speed = b.decode_s16(11) / 1000.0
	_lean_vel = b.decode_s16(13) / 1000.0
	input_lean = b.decode_s8(15) / 127.0
	input_brake = b.decode_u8(16) / 255.0
	input_push = b.decode_u8(17) / 255.0
	input_drift = b.decode_u8(18) / 255.0
	drift = b.decode_u8(19) / 255.0
	_push_phase = b.decode_u8(20) / 255.0
	off_time = b.decode_u16(21) / 50.0
	_rejoin = b.decode_u8(23) / 50.0
	stop_s = b.decode_s16(24) / 20.0
	on_grass = maxf(absf(lateral) - (course.half_width - 0.25), 0.0)
	_edge_time = 0.0
	_stopped_for = 0.0


## Rides on by the rules, without showing it.
func _ride(seconds: float) -> void:
	if not riding:
		return
	var left := seconds
	while left > 0.0001:
		var dt := minf(left, 1.0 / 60.0)
		if mode == Mode.RIDE:
			_physics(dt)
		else:
			_off(dt)
		left -= dt


## Every frame.
func ride_on(delta: float) -> void:
	var silent := Friends.now() - _heard_at
	if silent > GONE_AFTER:
		visible = false
		return
	if silent > SLOW_AFTER:
		input_push = 0.0
		input_brake = maxf(input_brake, 0.5)
	if not _paused:
		_ride(delta)
	var k := exp(-delta / EASE)
	_off_s *= k
	_off_lateral *= k
	_off_lean *= k
	_place()
	_show()


## Shown where the easing has them, but ridden where the rules have them.
func _place() -> void:
	var kept := [course, coasting, s, lateral, lean]
	var at := whole_s() + _off_s
	if coast != null and at > _main.length - 2.0:
		course = coast
		coasting = true
		s = at - (_main.length - coast_lead)
	else:
		course = _main
		coasting = false
		s = at
	s = clampf(s, 0.0, course.length)
	lateral += _off_lateral
	lean += _off_lean
	super()
	if coasting:
		global_position += town_shift
	course = kept[0]
	coasting = kept[1]
	s = kept[2]
	lateral = kept[3]
	lean = kept[4]


func _show() -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var far := camera.global_position.distance_to(body_position())
	visible = far > TOO_NEAR
	_label.position = _model.position + Vector3(0.0, 2.05, 0.0)
	_label.visible = far < NAME_FAR
	_label.modulate.a = smoothstep(2.0, 4.0, far)
	_label.outline_modulate.a = _label.modulate.a * 0.7
