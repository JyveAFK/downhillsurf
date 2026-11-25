extends Control
## The title screen: pick the seed, mountain, path and time of day, then ride. Options opens
## the settings card. Started with command-line options for testing (--autoplay, --tour...),
## it goes straight to the ride.

const MAIN := "res://game/main.tscn"

var _menu: PanelContainer
var _options: OptionsMenu
var _seed_box: SpinBox
var _t := 0.0
var _clouds: Array = []
var _cloud_layer: Control


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "--autoplay" or arg.begins_with("--tour=") or arg.begins_with("--shots="):
			get_tree().change_scene_to_file.call_deferred(MAIN)
			return
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = Ui.theme()
	# A soft sky over a hazy blue bay.
	var sky := TextureRect.new()
	sky.set_anchors_preset(Control.PRESET_FULL_RECT)
	sky.stretch_mode = TextureRect.STRETCH_SCALE
	sky.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.52, 0.66, 0.68, 1.0])
	g.colors = PackedColorArray([Color(0.3, 0.55, 0.9), Color(0.62, 0.8, 0.97), Color(0.98, 0.9, 0.78), Color(0.42, 0.66, 0.86), Color(0.16, 0.38, 0.66)])
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(0, 1)
	gt.width = 4
	gt.height = 256
	sky.texture = gt
	add_child(sky)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 9:
		_clouds.append([rng.randf(), rng.randf_range(0.08, 0.5), rng.randf_range(0.6, 1.4), rng.randf_range(0.004, 0.012)])
	_cloud_layer = Control.new()
	_cloud_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cloud_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cloud_layer.draw.connect(_draw_clouds)
	add_child(_cloud_layer)

	_menu = Ui.card(self, 0.62)
	var v := _menu.get_child(0) as VBoxContainer
	v.add_child(Ui.title("Downhill Surf", 56))
	var sub := Ui.text("A slow, dreamy longboard ride down to the sea.", 20)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	var seed_row := HBoxContainer.new()
	seed_row.add_theme_constant_override("separation", 10)
	_seed_box = SpinBox.new()
	_seed_box.min_value = 0
	_seed_box.max_value = 999999
	_seed_box.value = GameSettings.ride_seed
	_seed_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_seed_box.value_changed.connect(func(x: float) -> void: GameSettings.ride_seed = int(x))
	seed_row.add_child(_seed_box)
	seed_row.add_child(Ui.button("Random", func() -> void: _seed_box.value = randi() % 100000))
	v.add_child(Ui.row("Seed", seed_row, 150.0))
	v.add_child(Ui.row("Mountain", Ui.options(["Towering: big peak, high view", "Long: 3x higher, longer road", "Steep: 3x higher, same length"], GameSettings.mountain, func(i: int) -> void: GameSettings.mountain = i), 150.0))
	v.add_child(Ui.row("Path", Ui.options(["Thin: a gravel path", "Medium: a narrow lane", "Wide: a two-lane road"], GameSettings.path_width, func(i: int) -> void: GameSettings.path_width = i), 150.0))
	v.add_child(Ui.row("Time of day", Ui.options(GameSettings.TIME_NAMES, GameSettings.time_of_day, func(i: int) -> void: GameSettings.time_of_day = i), 150.0))
	var ride := Ui.button("Ride", _ride, 60.0)
	v.add_child(ride)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	var opt := Ui.button("Options", _show_options, 46.0)
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(opt)
	if not OS.has_feature("web"):
		var quit := Ui.button("Quit", func() -> void: get_tree().quit(), 46.0)
		quit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		buttons.add_child(quit)
	v.add_child(buttons)
	v.add_child(Ui.text("Lean A / D · Brake S or Space · W push off, or tuck when rolling\nRun out onto the grass to stop and look around · C camera · Esc menu", 15))
	_menu.custom_minimum_size = Vector2(640, 0)

	_options = OptionsMenu.new()
	_options.visible = false
	add_child(_options)
	_options.closed.connect(func() -> void:
		_options.visible = false
		_menu.visible = true
		ride.grab_focus())
	ride.grab_focus.call_deferred()


func _ride() -> void:
	GameSettings.save_settings()
	get_tree().change_scene_to_file(MAIN)


func _show_options() -> void:
	_menu.visible = false
	_options.visible = true


func _process(delta: float) -> void:
	_t += delta
	if _cloud_layer != null:
		_cloud_layer.queue_redraw()


func _draw_clouds() -> void:
	var sz := _cloud_layer.size
	for c: Array in _clouds:
		var x := fmod(float(c[0]) + _t * float(c[3]), 1.3) - 0.15
		var y: float = c[1]
		var k: float = c[2]
		var p := Vector2(x * sz.x, y * sz.y * 0.9)
		var r := 46.0 * k * sz.y / 900.0
		var col := Color(1, 1, 1, 0.85)
		for b: Array in [[0.0, 0.0, 1.0], [0.9, 0.25, 0.8], [-0.9, 0.3, 0.75], [1.7, 0.45, 0.55], [-1.6, 0.5, 0.5], [0.3, -0.45, 0.75]]:
			_cloud_layer.draw_circle(p + Vector2(b[0], b[1]) * r, r * float(b[2]), col)
		_cloud_layer.draw_rect(Rect2(p + Vector2(-1.6 * r, 0.35 * r), Vector2(3.2 * r, 0.55 * r)), col)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause") and _options.visible:
		_options.closed.emit()
