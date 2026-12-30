class_name RiggedRider
extends RefCounted
## Rides your own rigged character: poses its bones from code, so it needs no animations.
## RiderModel uses it by itself when your character has a humanoid skeleton and none of the
## animations RiderModel knows by name.
##
## Works with the bone names of Mixamo, Unreal and Blender rigs and of Godot's own humanoid
## skeleton. The character may face any way, be any size and rest in a T or an A pose: it is
## all measured from its bones at rest. Feet are put where they should be and the knees and
## elbows follow, so the feet stay on the deck however the rider moves.
##
## A Pose says where things are in the RiderModel's space (origin between the feet, -Z down the
## road), in shares of the character's own leg and arm length. `update()` picks the poses that
## fit the ride, mixes them and turns the bones. The numbers to change a pose are in the
## functions named after it: _ride(), _tuck(), _push(), _sit() and so on.
##
## The bone maths comes from SkinnedRider in JyveAFK/NoisyRacer.

## Names each bone may have, once plain() has dropped what differs between rigs.
const MIDDLE := {"Hips": ["hips", "pelvis"], "Head": ["head"]}
const SIDES := {
	"UpperArm": ["upperarm", "arm"], "LowerArm": ["lowerarm", "forearm"], "Hand": ["hand"],
	"UpperLeg": ["upperleg", "upleg", "thigh"], "LowerLeg": ["lowerleg", "leg", "shin", "calf"],
	"Foot": ["foot"],
}
## Where the feet stand along the board (m), as the board's FootFront and FootBack markers.
const FRONT_Z := -0.25
const BACK_Z := 0.25
## How far the fingers are closed, each joint (radians).
const CURL := 0.3


## One pose. Turns are (pitch forwards, turn to the right, tip to the right) in radians.
class Pose:
	var hips := Vector3(0.0, 0.95, 0.0) ## x, z in metres; y in leg lengths above the ankles
	var pelvis := Vector3.ZERO
	var chest := Vector3.ZERO
	var head := Vector3.ZERO
	## From shoulder to wrist, in arm lengths, turned with the chest. [left, right]
	var hands: Array[Vector3] = [Vector3(-0.15, -0.95, -0.05), Vector3(0.15, -0.95, -0.05)]
	## Which way the elbows point, turned with the chest.
	var elbows: Array[Vector3] = [Vector3(-0.35, -0.2, 1.0), Vector3(0.35, -0.2, 1.0)]
	## The middle of each foot on the ground or deck (m), and which way it points.
	var feet: Array[Vector3] = [Vector3(-0.11, 0.0, 0.0), Vector3(0.11, 0.0, 0.0)]
	var toes: Array[Vector3] = [Vector3(0.0, -0.12, 0.0), Vector3(0.0, 0.12, 0.0)]
	var on_deck: Array[float] = [0.0, 0.0] ## 1 = the foot tilts with the deck

	func mix(to: Pose, w: float) -> Pose:
		if w <= 0.001:
			return self
		hips = hips.lerp(to.hips, w)
		pelvis = pelvis.lerp(to.pelvis, w)
		chest = chest.lerp(to.chest, w)
		head = head.lerp(to.head, w)
		for i in 2:
			hands[i] = hands[i].lerp(to.hands[i], w)
			elbows[i] = elbows[i].lerp(to.elbows[i], w)
			feet[i] = feet[i].lerp(to.feet[i], w)
			toes[i] = toes[i].lerp(to.toes[i], w)
			on_deck[i] = lerpf(on_deck[i], to.on_deck[i], w)
		return self


var _bones: Skeleton3D
var _at := {} # "LeftHand" -> bone number
var _spine: Array[int] = [] # above the hips, up to where the arms begin
var _neck := -1
var _rest: Array[Transform3D] = [] # every bone at rest, in the skeleton
var _rest_body := Basis.IDENTITY # to their right, up and behind them, at rest
var _to_bones := Transform3D.IDENTITY # from the RiderModel into the skeleton
var _size := 1.0 # metres for one unit of the skeleton
var _leg := 1.0 # hip to ankle, metres
var _ankle := 0.1 # ankle above the sole, metres
var _instep := 0.06 # ankle to the middle of the foot, metres
var _head_height := 1.5

var _want: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO] # where the ankles should be, in the skeleton
var _t := 0.0
var _tuck_w := 0.0
var _brake_w := 0.0
var _push_w := 0.0
var _off_w := 0.0


## One for the character inside `model`, or null if it has no skeleton or not the bones.
static func make(model: Node3D) -> RiggedRider:
	for n in model.find_children("*", "Skeleton3D", true, false):
		var r := RiggedRider.new()
		r._bones = n
		if r._find_bones():
			r._measure(model)
			return r
	return null


## Where the head begins, above the feet, when standing (m).
func head_height() -> float:
	return _head_height


## Poses the bones for this frame. `deck` moves a point on a level deck to where the tilted
## deck has it, in the RiderModel's space.
func update(m: RiderModel, delta: float, deck: Transform3D) -> void:
	_t += delta
	var ease_in := 1.0 - exp(-delta * 7.0)
	_tuck_w = lerpf(_tuck_w, m.tuck, ease_in)
	_brake_w = lerpf(_brake_w, m.brake, ease_in)
	_push_w = lerpf(_push_w, m.push, ease_in)
	_off_w = lerpf(_off_w, 1.0 if m.off else 0.0, 1.0 - exp(-delta * 9.0))
	var pose: Pose
	if _off_w < 0.995:
		pose = _ride(m.lean, m.speed)
		pose.mix(_brake(), smoothstep(0.0, 1.0, _brake_w))
		pose.mix(_tuck(m.lean), smoothstep(0.0, 1.0, _tuck_w))
		pose.mix(_push(m.push_phase), smoothstep(0.0, 1.0, _push_w))
		if _off_w > 0.005:
			pose.mix(_on_foot(m), _off_w)
	else:
		pose = _on_foot(m)
	_apply(pose, deck)


## How far each ankle is from where the pose wants it (mm): more than a few and the legs are too
## short for it. For tools/rider_poses.gd.
func feet_off() -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in 2:
		var at := _bones.get_bone_global_pose(_at[["LeftFoot", "RightFoot"][i]]).origin
		out.append(roundi(at.distance_to(_want[i]) * _size * 1000.0))
	return out


# --- The poses ----------------------------------------------------------------------------

## Standing sideways on the board, left foot in front, looking down the road. `lean` is -1 (left,
## towards the heels) to 1 (right, towards the toes).
func _ride(lean: float, speed: float) -> Pose:
	var p := Pose.new()
	var toe := maxf(lean, 0.0)
	var heel := maxf(-lean, 0.0)
	var breath := sin(_t * 1.7)
	var buzz := sin(_t * 23.0) * clampf(speed / 20.0, 0.0, 1.0) # the road in the knees
	p.hips = Vector3(-0.05 - heel * 0.05 - toe * 0.14, 0.9 - heel * 0.16 - toe * 0.24 + buzz * 0.004 + breath * 0.004, 0.0)
	# The whole rider tips with the lean; the back stays a little more upright.
	p.pelvis = Vector3(0.12 + heel * 0.2 - toe * 0.1, 1.1, 0.0)
	p.chest = Vector3(0.2 + heel * 0.35 - toe * 0.5, 0.8 - heel * 0.25 + toe * 0.1, 0.0)
	p.head = Vector3(0.02, 0.12 + lean * 0.3, -lean * 0.4)
	p.hands = [
		Vector3(-0.52 - absf(lean) * 0.2, -0.68 + absf(lean) * 0.28 + breath * 0.02, -0.3 - heel * 0.3),
		Vector3(0.5 + absf(lean) * 0.25, -0.68 + absf(lean) * 0.3 - breath * 0.02, -0.22 - heel * 0.4)]
	_stand_on_board(p)
	return p


## Weight back and low, arms out.
func _brake() -> Pose:
	var p := Pose.new()
	p.hips = Vector3(-0.1, 0.7, 0.07)
	p.pelvis = Vector3(0.35, 1.2, 0.0)
	p.chest = Vector3(0.5, 0.85, 0.0)
	p.head = Vector3(0.05, 0.12, 0.0)
	p.hands = [Vector3(-0.75, -0.25, -0.4), Vector3(0.8, -0.3, -0.25)]
	_stand_on_board(p)
	return p


## Folded low over the front knee, hands together in front.
func _tuck(lean: float) -> Pose:
	var p := Pose.new()
	p.hips = Vector3(-0.08, 0.62, 0.06)
	p.pelvis = Vector3(0.75, 0.75, 0.0)
	p.chest = Vector3(1.15, 0.35, 0.0)
	p.head = Vector3(0.25, 0.05 + lean * 0.25, -lean * 0.2)
	p.hands = [Vector3(0.14, -0.55, -0.5), Vector3(-0.14, -0.6, -0.48)]
	p.elbows = [Vector3(-1.0, -0.2, 0.5), Vector3(1.0, -0.2, 0.5)]
	_stand_on_board(p)
	return p


## One push with the back foot; `phase` is 0..1 through it. The foot is on the ground, going
## back, for the first 0.45 (when the Rider gets its shove).
func _push(phase: float) -> Pose:
	var p := Pose.new()
	var down := phase < 0.45
	var k := phase / 0.45 if down else (phase - 0.45) / 0.55
	var swing := lerpf(-0.2, 0.36, k) if down else lerpf(0.36, -0.2, smoothstep(0.0, 1.0, k))
	var lift := 0.0 if down else sin(k * PI) * 0.16
	var stride := clampf((swing - 0.08) / 0.28, -1.0, 1.0)
	p.hips = Vector3(0.09, 0.73, 0.02)
	p.pelvis = Vector3(0.3, 0.12, 0.0)
	p.chest = Vector3(0.42, 0.05 + stride * 0.15, 0.0)
	p.head = Vector3(0.05, 0.0, 0.0)
	p.hands = [Vector3(-0.35, -0.8, 0.1 + stride * 0.4), Vector3(0.35, -0.8, 0.1 - stride * 0.4)]
	p.feet = [Vector3(0.0, 0.0, FRONT_Z + 0.03), Vector3(0.23, lift - Rider.DECK_HEIGHT, swing)]
	p.toes = [Vector3(0.0, 0.15, 0.0), Vector3(clampf(stride, 0.0, 1.0) * 0.5 + lift, 0.1, 0.0)]
	p.on_deck = [1.0, 0.0]
	return p


func _stand_on_board(p: Pose) -> void:
	p.feet = [Vector3(0.0, 0.0, FRONT_Z), Vector3(0.0, 0.0, BACK_Z)]
	p.toes = [Vector3(0.0, 0.95, 0.0), Vector3(0.0, 1.5, 0.0)]
	p.on_deck = [1.0, 1.0]


## Off the board: standing, sitting down after a while, or happy to have arrived.
func _on_foot(m: RiderModel) -> Pose:
	var p := _stand()
	if m.ending:
		var joy := 1.0 - smoothstep(m.celebrate_time - 0.6, m.celebrate_time, m.off_time)
		return p.mix(_celebrate(m.off_time), joy)
	return p.mix(_sit(), smoothstep(0.0, 1.0, (m.off_time - m.sit_after) / 1.1))


func _stand() -> Pose:
	var p := Pose.new()
	var breath := sin(_t * 1.6)
	var shift := sin(_t * 0.45)
	p.hips = Vector3(shift * 0.025, 0.975 + breath * 0.002, 0.0)
	p.pelvis = Vector3(0.0, 0.0, shift * 0.03)
	p.chest = Vector3(0.02 + breath * 0.012, shift * 0.04, -shift * 0.03)
	p.head = Vector3(0.0, sin(_t * 0.31) * 0.25, 0.0)
	p.hands = [Vector3(-0.2, -0.93, -0.1 + breath * 0.01), Vector3(0.2, -0.93, -0.1 + breath * 0.01)]
	return p


## On the grass, knees up, forearms resting on them.
func _sit() -> Pose:
	var p := Pose.new()
	var breath := sin(_t * 1.4)
	p.hips = Vector3(0.0, (0.1 - _ankle) / _leg, 0.1)
	p.pelvis = Vector3(-0.2, 0.0, 0.0)
	p.chest = Vector3(0.22 + breath * 0.012, 0.0, 0.0)
	p.head = Vector3(0.0, sin(_t * 0.31) * 0.3, 0.0)
	p.hands = [Vector3(-0.02, -0.42, -0.72), Vector3(0.02, -0.42, -0.72)]
	p.elbows = [Vector3(-0.8, -0.6, 0.3), Vector3(0.8, -0.6, 0.3)]
	p.feet = [Vector3(-0.13, 0.0, -0.42), Vector3(0.13, 0.0, -0.42)]
	return p


## Two little hops, then a big wave with the right arm.
func _celebrate(time: float) -> Pose:
	var p := _stand()
	if time < 0.9:
		var hop := absf(sin(time / 0.45 * PI))
		p.hips.y = 0.86 + hop * 0.1
		for i in 2:
			p.feet[i].y = hop * 0.13
			p.toes[i].x = hop * 0.5
		p.hips.y += hop * 0.13 / _leg
		p.hands = [Vector3(-0.45, 0.65, -0.35), Vector3(0.45, 0.65, -0.35)]
		p.elbows = [Vector3(-1.0, -0.4, 0.0), Vector3(1.0, -0.4, 0.0)]
		return p
	p.hands[0] = Vector3(-0.35, -0.85, -0.05)
	p.hands[1] = Vector3(0.4 + sin(time * 9.0) * 0.22, 0.82, -0.2)
	p.elbows[1] = Vector3(1.0, -0.3, -0.1)
	p.chest.z = -0.06
	return p


# --- Turning the bones --------------------------------------------------------------------

static func _turned(v: Vector3) -> Basis:
	return Basis.from_euler(Vector3(-v.x, -v.y, -v.z), EULER_ORDER_YXZ)


func _apply(p: Pose, deck: Transform3D) -> void:
	var axes := _to_bones.basis.orthonormalized()
	var pelvis := axes * _turned(p.pelvis)
	var chest := axes * _turned(p.chest)
	var head := axes * _turned(p.head)
	# The hips, then the back bone by bone, from how the hips are turned to how the chest is.
	var hip_mid := _to_bones * Vector3(p.hips.x, _ankle + p.hips.y * _leg, p.hips.z)
	var turn := pelvis * _rest_body.inverse()
	var hips: int = _at["Hips"]
	var rest_mid: Vector3 = (_rest[_at["LeftUpperLeg"]].origin + _rest[_at["RightUpperLeg"]].origin) * 0.5
	var spot := hip_mid + turn * (_rest[hips].origin - rest_mid)
	var under := _bones.get_bone_parent(hips)
	_bones.set_bone_pose_position(hips, _bones.get_bone_global_pose(under).affine_inverse() * spot if under >= 0 else spot)
	_turn(hips, turn)
	for i in _spine.size():
		_turn(_spine[i], pelvis.slerp(chest, float(i + 1) / _spine.size()) * _rest_body.inverse())
	if _neck >= 0:
		_turn(_neck, chest.slerp(head, 0.5) * _rest_body.inverse())
	_turn(_at["Head"], head * _rest_body.inverse())

	for i in 2:
		var side: String = ["Left", "Right"][i]
		# The leg: the sole where the pose has it, on the tilted deck or level.
		var flat := Transform3D(_turned(p.toes[i]), p.feet[i])
		var foot := flat.interpolate_with(deck * flat, p.on_deck[i])
		var ankle := _to_bones * (foot * Vector3(0.0, _ankle, _instep))
		_want[i] = ankle
		# Knees go the way the toes and the hips point, between them.
		var knee := (-(axes * foot.basis).z - pelvis.z).normalized()
		_reach(side + "UpperLeg", side + "LowerLeg", side + "Foot", ankle, knee, -_rest_body.z)
		_turn(_at[side + "Foot"], axes * foot.basis.orthonormalized() * _rest_body.inverse())
		var shoulder := _bones.get_bone_global_pose(_at[side + "UpperArm"]).origin
		var arm := _long(side + "UpperArm", side + "LowerArm") + _long(side + "LowerArm", side + "Hand")
		_reach(side + "UpperArm", side + "LowerArm", side + "Hand", shoulder + chest * p.hands[i] * arm,
				chest * p.elbows[i], _rest_body.z)


## An arm or leg, with its end at `to` and the joint in the middle on the side of `way`.
## `rest_way` is that side at rest.
func _reach(first: String, second: String, end: String, to: Vector3, way: Vector3, rest_way: Vector3) -> void:
	var from := _bones.get_bone_global_pose(_at[first]).origin
	var a := _long(first, second)
	var b := _long(second, end)
	var along := to - from
	var l := clampf(along.length(), absf(a - b) * 1.001, (a + b) * 0.9995)
	along = along.normalized()
	var d := (a * a - b * b + l * l) / (2.0 * l)
	var out := (way - along * way.dot(along)).normalized()
	var middle := from + along * d + out * sqrt(maxf(a * a - d * d, 0.0))
	to = from + along * l
	# Both bones turn about the joint's own hinge. (Not by `way`: a thigh folded up past it, as in
	# a tuck, would flip half a turn about its length and flatten the seat.)
	var hinge := along.cross(out)
	var rest_middle := _rest[_at[second]].origin
	_turn(_at[first], _frame(middle - from, hinge.cross(middle - from)) * _frame(rest_middle - _rest[_at[first]].origin, rest_way).inverse())
	_turn(_at[second], _frame(to - middle, hinge.cross(to - middle)) * _frame(_rest[_at[end]].origin - rest_middle, rest_way).inverse())


## Turns a bone by this much from how it is at rest, in the skeleton (parents first).
func _turn(bone: int, by: Basis) -> void:
	var wanted := by * _rest[bone].basis
	var under := _bones.get_bone_parent(bone)
	if under >= 0:
		wanted = _bones.get_bone_global_pose(under).basis.orthonormalized().inverse() * wanted
	_bones.set_bone_pose_rotation(bone, wanted.orthonormalized().get_rotation_quaternion())


static func _frame(along: Vector3, way: Vector3) -> Basis:
	var y := along.normalized()
	var z := (way - y * way.dot(y)).normalized()
	return Basis(y.cross(z), y, z)


func _long(from: String, to: String) -> float:
	return _rest[_at[from]].origin.distance_to(_rest[_at[to]].origin)


# --- Getting to know the character --------------------------------------------------------

## "mixamorig:LeftArm", "upper_arm.L" and "LeftUpperArm" without what differs.
static func _plain(bone: String) -> String:
	var out := bone.get_slice(":", bone.get_slice_count(":") - 1).to_lower()
	for drop: String in ["_", ".", " ", "-"]:
		out = out.replace(drop, "")
	return out.trim_prefix("mixamorig")


func _find_bones() -> bool:
	var found := {}
	for i in _bones.get_bone_count():
		found.get_or_add(_plain(_bones.get_bone_name(i)), i)
	var wanted := MIDDLE.duplicate()
	for part: String in SIDES:
		for side: String in ["Left", "Right"]:
			var names: Array[String] = []
			for n: String in SIDES[part]:
				names.append(side.to_lower() + n)
				names.append(n + side.left(1).to_lower())
			wanted[side + part] = names
	for bone: String in wanted:
		for n: String in wanted[bone]:
			if found.has(n):
				_at[bone] = found[n]
				break
		if not _at.has(bone):
			return false
	return true


func _measure(model: Node3D) -> void:
	_bones.reset_bone_poses()
	for i in _bones.get_bone_count():
		var r := _bones.get_bone_global_rest(i)
		_rest.append(Transform3D(r.basis.orthonormalized(), r.origin))
	var hip_l := _rest[_at["LeftUpperLeg"]].origin
	var hip_r := _rest[_at["RightUpperLeg"]].origin
	var up := (_rest[_at["Head"]].origin - (hip_l + hip_r) * 0.5).normalized()
	var right := (hip_r - hip_l).slide(up).normalized()
	_rest_body = Basis(right, up, right.cross(up))
	# The back goes up to the last bone that both arms hang from.
	var left := _above(_at["LeftUpperArm"])
	for bone in _above(_at["RightUpperArm"]):
		if bone in left:
			_spine.push_front(bone)
	var neck := _bones.get_bone_parent(_at["Head"])
	if neck >= 0 and neck != _at["Hips"] and neck not in _spine:
		_neck = neck
	# From the skeleton to the RiderModel, whichever way the character stands in it.
	var out := Transform3D.IDENTITY
	var n: Node = _bones
	while n != model:
		if n is Node3D:
			out = (n as Node3D).transform * out
		n = n.get_parent()
	_size = out.basis.get_scale().y
	_to_bones = out.affine_inverse()
	var ground := _to_bones.origin # what they stand on, in the skeleton
	_leg = (_long("LeftUpperLeg", "LeftLowerLeg") + _long("LeftLowerLeg", "LeftFoot")) * _size
	var ankle := _rest[_at["LeftFoot"]].origin
	_ankle = maxf((ankle - ground).dot(up) * _size, 0.02)
	_head_height = (_rest[_at["Head"]].origin - ground).dot(up) * _size
	for toe in _bones.get_bone_children(_at["LeftFoot"]):
		_instep = clampf(-(_rest[toe].origin - ankle).dot(_rest_body.z) * _size * 0.45, 0.02, 0.12)
		break
	_close_hands()


## The bones it hangs from, up to the hips.
func _above(bone: int) -> Array[int]:
	var out: Array[int] = []
	var i := _bones.get_bone_parent(bone)
	while i >= 0 and i != _at["Hips"]:
		out.append(i)
		i = _bones.get_bone_parent(i)
	return out


## Bends the fingers a little towards the palm, but not the thumbs.
func _close_hands() -> void:
	for side: String in ["Left", "Right"]:
		var hand: int = _at[side + "Hand"]
		var arm := (_rest[hand].origin - _rest[_at[side + "LowerArm"]].origin).normalized()
		var palm := _rest_body.z.cross(arm) * (1.0 if side == "Left" else -1.0)
		var todo := Array(_bones.get_bone_children(hand))
		while not todo.is_empty():
			var bone: int = todo.pop_back()
			if _bones.get_bone_name(bone).to_lower().contains("thumb"):
				continue
			var next := _bones.get_bone_children(bone)
			todo.append_array(Array(next))
			var finger := arm if next.is_empty() else _rest[next[0]].origin - _rest[bone].origin
			var axis := finger.cross(palm)
			if axis.length_squared() > 0.0:
				var under := _rest[_bones.get_bone_parent(bone)].basis
				var bent := under.inverse() * Basis(axis.normalized(), CURL) * _rest[bone].basis
				_bones.set_bone_pose_rotation(bone, bent.orthonormalized().get_rotation_quaternion())
