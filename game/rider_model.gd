@tool
class_name RiderModel
extends Node3D
## The rider. Its own scene (rider_model.tscn), so the mesh and animations can be changed in
## the editor.
##
## Origin: at the feet, standing on the board's deck (the Rider puts it there); the rider
## faces along -Z (down the road), with the board under their feet.
##
## Make it your own: add your character as a child of the RiderModel node (the built-in
## blocky figure only appears while the node has no children of its own). If your character
## has a humanoid skeleton (Mixamo's, for one) and none of the animations below, its bones are
## posed from code (rigged_rider.gd), whichever way it faces, and nothing more is needed. If it
## has an AnimationPlayer with any of these animations, those are used instead (any that are
## missing are simply skipped; names are matched without caring about case or a "Library/"
## prefix):
##
##   Loops (set them to loop, or they are set to loop for you):
##     ride_idle   standing on the board, knees soft, arms relaxed
##     lean_left   leaning into a left bend (full lean); blended with ride_idle and lean_right
##     lean_right  leaning into a right bend (full lean)
##     tuck        crouched low for speed
##     brake       weight back, braking
##     push        one push with the back foot, about 0.85 s, looping
##     stand_idle  standing on the grass beside the board, looking at the view
##     sit_idle    sitting on the grass
##   One-shots:
##     step_off    stepping off the board onto the grass (then stand_idle)
##     sit_down    from standing to sitting (then sit_idle)
##     hop_on      stepping back onto the board (then ride_idle)
##     celebrate   the ride is over: stepped off at the seaside (wave, smile, jump for joy;
##                 then stand_idle). Played instead of step_off at the end.
##
## When the rider is off the board, the Rider moves this node to the spot beside the board
## (and turns it to face back up the road), so animate stand/sit in place.
##
## Or drive it all yourself: attach your own script that `extends RiderModel` and override
## `_pose(delta)`; the values below are set every frame before it is called.

## -1..1: how far into a bend the rider leans (-1 full left, +1 full right).
var lean := 0.0
var speed := 0.0
## 0..1 each.
var tuck := 0.0
var brake := 0.0
var push := 0.0
## 0..1 through the current push.
var push_phase := 0.0
## True while stood (or sat) on the grass beside the board.
var off := false
## Seconds since stepping off.
var off_time := 0.0
## True after the finish: stepping off is the end of the ride (celebrate).
var ending := false
## Moves a point on the level deck to where the tilted deck has it, in this node's space (so
## a rigged character's feet stay on it).
var deck := Transform3D.IDENTITY
## Worn by every mesh of your character (empty: their own materials). Set here, it stays on
## when you swap the model for another.
@export var material: Material:
	set(v):
		material = v
		if is_node_ready():
			_wear()
## Seconds after stepping off when the rider sits down.
@export var sit_after := 2.2
## At the end, the rider waves this long before settling (and sits later).
@export var celebrate_time := 4.0

## The names of the animations above.
const CLIPS := ["ride_idle", "lean_left", "lean_right", "tuck", "brake", "push", "stand_idle",
	"sit_idle", "step_off", "sit_down", "hop_on", "celebrate"]

var _worn: Material # the material put on last
var _rig: RiggedRider
var _anim: AnimationPlayer
var _tree: AnimationTree
var _names := {}
var _was_off := false
var _sat := false
var _t := 0.0

# The placeholder figure.
var _body: Node3D
var _arm_l: Node3D
var _arm_r: Node3D
var _leg_l: Node3D
var _leg_r: Node3D
var _hair: Node3D
var _tops: Array[MeshInstance3D] = []


func _ready() -> void:
	_wear()
	if get_child_count() == 0:
		_build_placeholder()
	elif not Engine.is_editor_hint():
		_anim = _find_player(self)
		if _anim != null:
			_build_tree()
		else:
			_rig = RiggedRider.make(self)
			if _rig != null:
				# Whatever else it plays (a bare T-pose, say) would fight over the bones.
				for mixer: AnimationMixer in find_children("*", "AnimationMixer", true, false):
					mixer.active = false


func _wear() -> void:
	if get_child_count() == 0:
		return
	for mesh: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		if material != null or mesh.material_override == _worn:
			mesh.material_override = material
	_worn = material


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	_t += delta
	_pose(delta)
	_was_off = off


## Called every frame with the inputs above set. Override it to drive your own model.
func _pose(delta: float) -> void:
	if _body != null:
		_pose_placeholder()
	elif _tree != null:
		_pose_tree()
	elif _rig != null:
		_rig.update(self, delta, deck)


## A friend's colour, to tell riders apart: the built-in figure's shirt. A model of your own
## stays as it is, unless a script on it has this function too.
func tint(c: Color) -> void:
	for part in _tops:
		(part.material_override as ShaderMaterial).set_shader_parameter("albedo", c)


## How high a rigged character's face is above their feet, for the camera (0 = not known).
func face_height() -> float:
	return _rig.head_height() + 0.08 if _rig != null else 0.0


# --- Animations ---------------------------------------------------------------------------

## The first AnimationPlayer with an animation we know. (A character sent without any still
## has a player, holding only its resting pose.)
func _find_player(n: Node) -> AnimationPlayer:
	if n is AnimationPlayer:
		for full: String in (n as AnimationPlayer).get_animation_list():
			if _short(full) in CLIPS:
				return n
	for c in n.get_children():
		var p := _find_player(c)
		if p != null:
			return p
	return null


static func _short(full: String) -> String:
	return full.get_slice("/", full.get_slice_count("/") - 1).to_lower()


func _build_tree() -> void:
	for full: String in _anim.get_animation_list():
		_names[_short(full)] = full
	for loop: String in ["ride_idle", "lean_left", "lean_right", "tuck", "brake", "push", "stand_idle", "sit_idle"]:
		if _names.has(loop):
			_anim.get_animation(_names[loop]).loop_mode = Animation.LOOP_LINEAR
	var bt := AnimationNodeBlendTree.new()
	var lean_space := AnimationNodeBlendSpace1D.new()
	lean_space.min_space = -1.0
	lean_space.max_space = 1.0
	for p: Array in [["lean_left", -1.0], ["ride_idle", 0.0], ["lean_right", 1.0]]:
		if _names.has(p[0]):
			lean_space.add_blend_point(_clip(p[0]), p[1])
	var last := "lean"
	bt.add_node("lean", lean_space)
	# Each overlay blends its clip over what came before, by its own amount.
	for o: String in ["brake", "tuck", "push"]:
		if not _names.has(o):
			continue
		bt.add_node(o + "_clip", _clip(o))
		bt.add_node(o, AnimationNodeBlend2.new())
		bt.connect_node(o, 0, last)
		bt.connect_node(o, 1, o + "_clip")
		last = o
	if _names.has("hop_on"):
		bt.add_node("hop_on_clip", _clip("hop_on"))
		bt.add_node("hop_on", _one_shot())
		bt.connect_node("hop_on", 0, last)
		bt.connect_node("hop_on", 1, "hop_on_clip")
		last = "hop_on"
	# Off the board: stand, then sit.
	var off_last := ""
	if _names.has("stand_idle") or _names.has("sit_idle"):
		var stand := "stand_idle" if _names.has("stand_idle") else "sit_idle"
		bt.add_node("stand_clip", _clip(stand))
		off_last = "stand_clip"
		if _names.has("sit_idle") and stand != "sit_idle":
			bt.add_node("sit_clip", _clip("sit_idle"))
			bt.add_node("sit", AnimationNodeBlend2.new())
			bt.connect_node("sit", 0, off_last)
			bt.connect_node("sit", 1, "sit_clip")
			off_last = "sit"
		for shot: String in ["sit_down", "step_off", "celebrate"]:
			if _names.has(shot):
				bt.add_node(shot + "_clip", _clip(shot))
				bt.add_node(shot, _one_shot())
				bt.connect_node(shot, 0, off_last)
				bt.connect_node(shot, 1, shot + "_clip")
				off_last = shot
		bt.add_node("off", AnimationNodeBlend2.new())
		bt.connect_node("off", 0, last)
		bt.connect_node("off", 1, off_last)
		last = "off"
	bt.connect_node("output", 0, last)
	_tree = AnimationTree.new()
	_tree.name = "RiderAnimationTree"
	_anim.add_sibling(_tree)
	_tree.anim_player = _tree.get_path_to(_anim)
	_tree.tree_root = bt
	_tree.active = true


func _clip(short: String) -> AnimationNodeAnimation:
	var a := AnimationNodeAnimation.new()
	a.animation = _names[short]
	return a


func _one_shot() -> AnimationNodeOneShot:
	var o := AnimationNodeOneShot.new()
	o.fadein_time = 0.15
	o.fadeout_time = 0.25
	return o


func _tree_set(param: String, value: Variant) -> void:
	var path := "parameters/%s" % param
	if _tree.get(path) != null:
		_tree.set(path, value)


func _fire(shot: String) -> void:
	if _names.has(shot):
		_tree_set(shot + "/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)


func _pose_tree() -> void:
	_tree_set("lean/blend_position", clampf(lean, -1.0, 1.0))
	_tree_set("brake/blend_amount", brake)
	_tree_set("tuck/blend_amount", tuck)
	_tree_set("push/blend_amount", push)
	var sitting := off and off_time > _sit_time()
	_tree_set("off/blend_amount", 1.0 if off else 0.0)
	_tree_set("sit/blend_amount", 1.0 if sitting else 0.0)
	if off and not _was_off:
		_sat = false
		_fire("celebrate" if ending and _names.has("celebrate") else "step_off")
	elif not off and _was_off:
		_fire("hop_on")
	if sitting and not _sat:
		_sat = true
		_fire("sit_down")


# --- The placeholder figure ---------------------------------------------------------------

## When the rider sits down after stepping off (at the end they stay standing, taking in
## the view).
func _sit_time() -> float:
	return 1e9 if ending else sit_after


func _pose_placeholder() -> void:
	var sway := sin(_t * 1.7) * 0.06
	var l := lean * 0.78 # back to radians for the old poses
	if off:
		var st := _sit_time()
		var sit := smoothstep(st, st + 1.0, off_time)
		# At the end: a little hop for joy, then a big wave overhead.
		var joy := 1.0 - smoothstep(celebrate_time - 0.6, celebrate_time, off_time) if ending else 0.0
		var hop := absf(sin(off_time / 0.45 * PI)) * 0.2 if ending and off_time < 0.9 else 0.0 # two little hops
		_body.position = Vector3(0.0, -sit * 0.62 + hop, 0.0)
		_body.rotation = Vector3.ZERO
		_leg_l.rotation = Vector3(sit * 1.45 + hop * 1.2, 0.0, 0.0)
		_leg_r.rotation = Vector3(sit * 1.35 + hop * 1.2, 0.0, 0.0)
		_leg_r.position.x = 0.1
		var rest := sin(_t * 0.8) * 0.03
		_arm_l.rotation = Vector3(sit * 0.5, 0.0, -0.18 - sit * 0.35 + rest)
		_arm_r.rotation = Vector3(sit * 0.5, 0.0, 0.18 + sit * 0.35 - rest)
		if joy > 0.0:
			# Right arm up and waving side to side; the left a little out.
			var wave := sin(off_time * 9.0) * 0.35
			_arm_r.rotation = _arm_r.rotation.lerp(Vector3(0.0, 0.0, 2.7 + wave), joy)
			_arm_l.rotation = _arm_l.rotation.lerp(Vector3(0.0, 0.0, -0.55), joy)
		_hair.rotation.x = -(0.1 + sin(_t * 1.3) * 0.04)
		return
	var crouch := 0.08 + brake * 0.12 + absf(l) * 0.1 + tuck * 0.28
	_body.position = Vector3(0.0, 0.01 - crouch, 0.0)
	_body.rotation = Vector3(-0.12 - brake * 0.25 - tuck * 0.55, 0.0, 0.0)
	if tuck > 0.5:
		_arm_l.rotation = Vector3(0.9, 0.0, -0.25)
		_arm_r.rotation = Vector3(0.9, 0.0, 0.25)
	else:
		_arm_l.rotation = Vector3(0.0, 0.0, -1.05 - l * 0.6 + sway)
		_arm_r.rotation = Vector3(0.0, 0.0, 1.05 - l * 0.6 - sway)
	# Pushing: the right foot swings back along the road and returns.
	var kick := sin(push_phase * TAU) * 0.55 - 0.15 if push > 0.5 else 0.0
	_leg_l.rotation = Vector3.ZERO
	_leg_r.rotation = Vector3(-kick, 0.0, 0.0)
	_leg_r.position.x = 0.14 if push > 0.5 else 0.1
	_hair.rotation.x = -(0.25 + speed * 0.03 + sin(_t * 9.0) * 0.05)


func _build_placeholder() -> void:
	var shader: Shader = load("res://shaders/toon.gdshader")
	_body = Node3D.new()
	_body.name = "Placeholder"
	# Internal, so it is not saved with the scene and does not count as a child of yours.
	add_child(_body, false, Node.INTERNAL_MODE_FRONT)
	var skin := Color(1.0, 0.84, 0.72)
	var top := Color(0.25, 0.62, 0.68)
	var shorts := Color(0.96, 0.92, 0.8)
	var shoe := Color(0.95, 0.95, 0.97)
	for x: float in [-0.1, 0.1]:
		# Each leg hangs from a hip pivot, so it can push and sit.
		var hip := Node3D.new()
		hip.position = Vector3(x, 0.9, 0.0)
		_body.add_child(hip)
		Board._part(hip, _box(Vector3(0.1, 0.08, 0.22)), shoe, shader, Vector3(0, 0.04 - 0.9, 0.02))
		# Knees soft and bent forwards (the rider faces -Z): the thigh slopes forwards
		# from the hip to the knee, the shin back from the knee to the foot.
		Board._part(hip, _capsule(0.055, 0.5), skin, shader, Vector3(0, 0.32 - 0.9, -0.005), Vector3(-0.18, 0, 0))
		Board._part(hip, _capsule(0.065, 0.42), shorts, shader, Vector3(0, 0.68 - 0.9, 0.0), Vector3(0.25, 0, 0))
		if x < 0.0:
			_leg_l = hip
		else:
			_leg_r = hip
	_tops = [Board._part(_body, _capsule(0.17, 0.62), top, shader, Vector3(0, 1.08, 0.02), Vector3(-0.15, 0, 0))]
	Board._part(_body, _box(Vector3(0.28, 0.32, 0.14)), Color(0.95, 0.78, 0.3), shader, Vector3(0, 1.12, 0.2), Vector3(-0.15, 0, 0))
	var head := Node3D.new()
	head.position = Vector3(0, 1.5, -0.02)
	_body.add_child(head)
	Board._part(head, _sphere(0.115), skin, shader, Vector3.ZERO)
	Board._part(head, _sphere(0.13), Color(0.98, 0.98, 1.0), shader, Vector3(0, 0.04, 0.01))
	_hair = Node3D.new()
	_hair.position = Vector3(0, -0.02, 0.1)
	head.add_child(_hair)
	Board._part(_hair, _box(Vector3(0.2, 0.22, 0.05)), Color(0.45, 0.28, 0.18), shader, Vector3(0, -0.1, 0.0))
	for side: float in [-1.0, 1.0]:
		var shoulder := Node3D.new()
		shoulder.position = Vector3(0.17 * side, 1.3, 0.02)
		_body.add_child(shoulder)
		_tops.append(Board._part(shoulder, _capsule(0.05, 0.55), top, shader, Vector3(0, -0.25, 0)))
		Board._part(shoulder, _sphere(0.05), skin, shader, Vector3(0, -0.53, 0))
		if side < 0.0:
			_arm_l = shoulder
		else:
			_arm_r = shoulder
	if not Engine.is_editor_hint():
		_pose_placeholder()


static func _capsule(r: float, h: float) -> CapsuleMesh:
	var c := CapsuleMesh.new()
	c.radius = r
	c.height = h
	c.radial_segments = 12
	c.rings = 4
	return c


static func _sphere(r: float) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = 16
	m.rings = 8
	return m


static func _box(size: Vector3) -> BoxMesh:
	return Board._box(size)
