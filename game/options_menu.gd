class_name OptionsMenu
extends PanelContainer
## The options card: volumes, controls, camera, speed blur, detail, quality and fullscreen. Every
## change is applied and saved at once (GameSettings, user://settings.cfg).

signal closed

var _bind_buttons := {}
var _waiting := ""


func _ready() -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.16, 0.3, 0.86)
	sb.set_corner_radius_all(18)
	sb.set_content_margin_all(26)
	add_theme_stylebox_override("panel", sb)
	set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	mouse_filter = Control.MOUSE_FILTER_STOP
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 12)
	add_child(outer)
	outer.add_child(Ui.title("Options", 36))
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 36)
	outer.add_child(cols)
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 10)
	left.custom_minimum_size = Vector2(440, 0)
	cols.add_child(left)
	var middle := VBoxContainer.new()
	middle.add_theme_constant_override("separation", 10)
	middle.custom_minimum_size = Vector2(440, 0)
	cols.add_child(middle)
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 8)
	right.custom_minimum_size = Vector2(440, 0)
	cols.add_child(right)

	left.add_child(Ui.text("Sound", 26))
	for bus: String in ["Master", "Music", "Wind", "Surf"]:
		var sl := HSlider.new()
		sl.min_value = 0.0
		sl.max_value = 1.0
		sl.step = 0.01
		sl.value = GameSettings.volume[bus]
		sl.custom_minimum_size = Vector2(200, 28)
		sl.value_changed.connect(func(v: float) -> void:
			GameSettings.volume[bus] = v
			_changed())
		left.add_child(Ui.row("Master volume" if bus == "Master" else bus, sl))
		if bus == "Music":
			left.add_child(Ui.row("Instrument", Ui.options(["By seed"] + GameSettings.INSTRUMENT_NAMES, GameSettings.music_instrument + 1, func(i: int) -> void:
				GameSettings.music_instrument = i - 1
				_changed())))
	left.add_child(Ui.text("View", 26))
	left.add_child(Ui.row("Camera", Ui.options(GameSettings.CAMERA_NAMES, GameSettings.camera_style, func(i: int) -> void:
		GameSettings.camera_style = i
		_changed())))
	var end_cam := HSlider.new()
	end_cam.min_value = GameSettings.END_CAMERA_RANGE.x
	end_cam.max_value = GameSettings.END_CAMERA_RANGE.y
	end_cam.step = 0.1
	end_cam.value = GameSettings.end_camera_distance
	end_cam.custom_minimum_size = Vector2(200, 28)
	end_cam.tooltip_text = "How close the camera circles you at the end: left is close on your face, right is a wide view of the bay."
	end_cam.value_changed.connect(func(v: float) -> void:
		GameSettings.end_camera_distance = v
		_changed())
	left.add_child(Ui.row("End camera", end_cam))
	var dof := CheckBox.new()
	dof.text = "Depth blur at the end"
	dof.button_pressed = GameSettings.depth_blur
	dof.toggled.connect(func(on: bool) -> void:
		GameSettings.depth_blur = on
		_changed())
	left.add_child(dof)
	var blur := CheckBox.new()
	blur.text = "Speed blur"
	blur.button_pressed = GameSettings.speed_blur
	blur.toggled.connect(func(on: bool) -> void:
		GameSettings.speed_blur = on
		_changed())
	left.add_child(blur)
	if not OS.has_feature("web"):
		var fs := CheckBox.new()
		fs.text = "Fullscreen"
		fs.button_pressed = GameSettings.fullscreen
		fs.toggled.connect(func(on: bool) -> void:
			GameSettings.fullscreen = on
			_changed())
		left.add_child(fs)

	middle.add_child(Ui.text("Drawing", 26))
	middle.add_child(Ui.row("Detail", Ui.options(GameSettings.DETAIL_NAMES, GameSettings.detail, func(i: int) -> void:
		GameSettings.detail = i
		_changed())))
	middle.add_child(Ui.row("Forest", Ui.options(GameSettings.FOREST_NAMES, GameSettings.forest, func(i: int) -> void:
		GameSettings.forest = i
		_changed())))
	var imposters := CheckBox.new()
	imposters.text = "Distant trees as imposters"
	imposters.button_pressed = GameSettings.tree_imposters
	imposters.tooltip_text = "Trees further off are flat pictures of the models, which are much lighter to draw. F4 switches it while riding."
	imposters.toggled.connect(func(on: bool) -> void:
		GameSettings.tree_imposters = on
		_changed())
	middle.add_child(imposters)
	var auto := CheckBox.new()
	auto.text = "Automatic quality"
	auto.button_pressed = GameSettings.auto_quality
	auto.tooltip_text = "Draws less when the ride gets slow, and more again when there is time to spare. Sharpness and Smooth edges stay as you set them, unless on Auto."
	auto.toggled.connect(func(on: bool) -> void:
		GameSettings.auto_quality = on
		_changed())
	middle.add_child(auto)
	middle.add_child(Ui.row("Sharpness", Ui.options(GameSettings.SHARPNESS_NAMES, GameSettings.SHARPNESS_CHOICES.find(GameSettings.sharpness), func(i: int) -> void:
		GameSettings.sharpness = GameSettings.SHARPNESS_CHOICES[i]
		_changed())))
	middle.add_child(Ui.row("Smooth edges", Ui.options(GameSettings.EDGES_NAMES, GameSettings.smooth_edges, func(i: int) -> void:
		GameSettings.smooth_edges = i
		_changed())))
	middle.add_child(Ui.text("Detail and Forest change the amount of trees\non the next ride. Phone: fewer trees, no blur\neffects, shorter shadows.", 15))

	right.add_child(Ui.text("Controls", 26))
	right.add_child(Ui.text("Click one, then press the new key or pad button.", 15))
	for a: String in GameSettings.ACTIONS:
		var b := Button.new()
		b.clip_text = true
		b.custom_minimum_size = Vector2(220, 0)
		b.pressed.connect(_start_rebind.bind(a, b))
		_bind_buttons[a] = b
		right.add_child(Ui.row(GameSettings.ACTIONS[a], b, 170.0))
	right.add_child(Ui.row("Touch controls", Ui.options(GameSettings.TOUCH_NAMES, GameSettings.touch_controls, func(i: int) -> void:
		GameSettings.touch_controls = i
		_changed()), 170.0))
	var tilt := CheckBox.new()
	tilt.text = "Tilt the phone to steer"
	tilt.button_pressed = GameSettings.tilt_steering
	tilt.toggled.connect(func(on: bool) -> void:
		GameSettings.tilt_steering = on
		_changed())
	right.add_child(tilt)
	right.add_child(Ui.button("Reset controls", func() -> void:
		GameSettings.reset_controls()
		_changed()))
	_refresh_bindings()

	var back := Ui.button("Back", func() -> void:
		_cancel_rebind()
		closed.emit(), 50.0)
	outer.add_child(back)
	visibility_changed.connect(func() -> void:
		if visible:
			back.grab_focus.call_deferred())


func _changed() -> void:
	GameSettings.apply()
	GameSettings.save_settings()
	_refresh_bindings()


func _refresh_bindings() -> void:
	for a: String in _bind_buttons:
		(_bind_buttons[a] as Button).text = GameSettings.binding_text(a)


func _start_rebind(action: String, b: Button) -> void:
	_cancel_rebind()
	_waiting = action
	b.text = "Press a key or button…"


func _cancel_rebind() -> void:
	_waiting = ""
	_refresh_bindings()


func _input(event: InputEvent) -> void:
	if _waiting == "" or not visible:
		return
	var e: InputEvent = null
	if event is InputEventKey and event.pressed and not event.echo:
		var k := event as InputEventKey
		var ne := InputEventKey.new()
		ne.physical_keycode = k.physical_keycode if k.physical_keycode != 0 else k.keycode
		e = ne
	elif event is InputEventJoypadButton and event.pressed:
		var ne := InputEventJoypadButton.new()
		ne.button_index = (event as InputEventJoypadButton).button_index
		e = ne
	elif event is InputEventJoypadMotion and absf(event.axis_value) > 0.6:
		var ne := InputEventJoypadMotion.new()
		ne.axis = (event as InputEventJoypadMotion).axis
		ne.axis_value = signf(event.axis_value)
		e = ne
	if e == null:
		return
	get_viewport().set_input_as_handled()
	GameSettings.rebind(_waiting, e)
	_waiting = ""
	_changed()
