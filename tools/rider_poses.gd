extends Node3D
## Every pose of the rider side by side: yours from the Models dock (ride/rider), or the
## placeholder. Run this scene to look at them (drag to turn round them), or save pictures with
##   godot res://tools/rider_poses.tscn -- --out=FOLDER
## It also says how far each foot is from where it should be, for a character posed from code.

## name, what the Rider tells the model, seconds since stepping off (-1 = riding)
const POSES := [
	["ride", {}, -1.0],
	["lean left", {"lean": -1.0}, -1.0],
	["lean right", {"lean": 1.0}, -1.0],
	["brake", {"brake": 1.0}, -1.0],
	["tuck", {"tuck": 1.0}, -1.0],
	["tuck, lean left", {"tuck": 1.0, "lean": -1.0}, -1.0],
	["tuck, lean right", {"tuck": 1.0, "lean": 1.0}, -1.0],
	["push, foot down", {"push": 1.0, "push_phase": 0.12}, -1.0],
	["push, foot back", {"push": 1.0, "push_phase": 0.44}, -1.0],
	["push, foot forward", {"push": 1.0, "push_phase": 0.75}, -1.0],
	["stand", {}, 1.5],
	["sit", {}, 20.0],
	["hop for joy", {"ending": true}, 0.22],
	["wave", {"ending": true}, 1.6],
]
const COLUMNS := 7
const MAX_LEAN := 0.78

var _camera: Camera3D
var _yaw := 0.6
var _all: Array[Array] = [] # [pose, model, lean node, board]


func _ready() -> void:
	var props := PropModels.apply(null)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.62, 0.78, 0.9)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.75, 0.82, 0.95)
	env.environment.ambient_light_energy = 0.45
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.8, 0.9, 0.0)
	sun.light_energy = 0.6
	sun.shadow_enabled = true
	add_child(sun)
	_camera = Camera3D.new()
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.size = 7.6
	add_child(_camera)
	for i in POSES.size():
		var spot := Node3D.new()
		add_child(spot)
		var riding: bool = POSES[i][2] < 0.0
		var board: Board = null
		if riding:
			var scene: PackedScene = props.board if props != null and props.board != null else load("res://game/board.tscn")
			var b := scene.instantiate()
			board = b as Board
			if board == null:
				board = Board.new()
				board.add_child(b)
			spot.add_child(board)
		var lean_node := Node3D.new()
		spot.add_child(lean_node)
		var rider_scene: PackedScene = props.rider_model if props != null and props.rider_model != null else load("res://game/rider_model.tscn")
		var r := rider_scene.instantiate()
		var model := r as RiderModel
		if model == null:
			model = RiderModel.new()
			model.add_child(r)
		model.position.y = Rider.DECK_HEIGHT if riding else 0.0
		lean_node.add_child(model)
		var label := Label3D.new()
		label.text = POSES[i][0]
		label.position = Vector3(0.0, -0.18, 0.0)
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.pixel_size = 0.004
		label.modulate = Color(0.1, 0.15, 0.25)
		label.outline_size = 0
		spot.add_child(label)
		_all.append([POSES[i], model, lean_node, board])
	_look()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_save(arg.get_slice("=", 1))


## The riders stand in rows across the picture, whichever way it looks at them.
func _look() -> void:
	var turned := Basis(Vector3.UP, _yaw)
	for i in _all.size():
		var row := floori(float(i) / COLUMNS)
		var spot := (_all[i][2] as Node3D).get_parent() as Node3D
		spot.position = turned * Vector3((i % COLUMNS - (COLUMNS - 1) * 0.5) * 1.75, 0.0, 0.0) + Vector3(0.0, (0.5 - row) * 2.4, 0.0)
	_camera.look_at_from_position(turned * Vector3(0.0, 1.2, 12.0) + Vector3(0.0, 0.8, 0.0), Vector3(0.0, 0.85, 0.0))


func _process(_delta: float) -> void:
	for a in _all:
		var model: RiderModel = a[1]
		var given: Dictionary = a[0][1]
		for key: String in given:
			model.set(key, given[key])
		model.speed = 12.0 if a[3] != null else 0.0
		model.off = a[3] == null
		model.off_time = a[0][2]
		if a[3] != null:
			var board: Board = a[3]
			board.lean = model.lean * MAX_LEAN
			(a[2] as Node3D).rotation.z = -board.lean
			var level := Transform3D(Basis.IDENTITY, model.position)
			model.deck = ((a[2] as Node3D).transform * level).affine_inverse() * board.deck_shift() * level


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and (event as InputEventMouseMotion).button_mask != 0:
		_yaw -= (event as InputEventMouseMotion).relative.x * 0.01
		_look()


func _save(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	for i in 60: # (the poses ease in)
		await get_tree().process_frame
	for view: Array in [["behind", 0.35], ["right", 1.45], ["front", 2.7], ["left", -1.3]]:
		_yaw = view[1]
		_look()
		for i in 3:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(dir.path_join(view[0] + ".png"))
	for a in _all:
		var rig: RiggedRider = (a[1] as RiderModel).get("_rig")
		if rig != null:
			print("%-20s feet off by %s mm" % [a[0][0], rig.feet_off()])
	get_tree().quit()
