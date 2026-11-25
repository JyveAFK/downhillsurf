class_name Hud
extends CanvasLayer
## Menu, loading bar, finish card, debug readout, speed blur and touch controls.

signal ride_requested(seed: int)
signal new_seed_requested
signal mountain_selected(index: int)

var blur: ColorRect
var touch_lean := 0.0
var touch_brake := 0.0
var touch_push := 0.0
var debug_visible := false

var _menu: PanelContainer
var _seed_box: SpinBox
var _mountain: OptionButton
var _loading: VBoxContainer
var _loading_label: Label
var _bar: ProgressBar
var _finish: PanelContainer
var _finish_label: Label
var _corner: Label
var _debug: Label
var _touch_hint: Control
var _touches := {} # index -> Vector2 screen fraction
var _cover: ColorRect
var _hint: Label
var _toast: Label
var _toast_time := 0.0


func _ready() -> void:
	layer = 1
	blur = ColorRect.new()
	blur.set_anchors_preset(Control.PRESET_FULL_RECT)
	blur.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sm := ShaderMaterial.new()
	sm.shader = load("res://shaders/speed_blur.gdshader")
	blur.material = sm
	add_child(blur)

	var theme := Theme.new()
	theme.default_font_size = 22
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = theme
	add_child(root)

	_corner = Label.new()
	_corner.position = Vector2(18, 12)
	_corner.modulate = Color(1, 1, 1, 0.75)
	_corner.add_theme_font_size_override("font_size", 18)
	_corner.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.5))
	root.add_child(_corner)

	_debug = Label.new()
	_debug.position = Vector2(18, 44)
	_debug.add_theme_font_size_override("font_size", 16)
	_debug.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	_debug.visible = false
	root.add_child(_debug)

	_menu = _card(root)
	var mv := _menu.get_child(0) as VBoxContainer
	mv.add_child(_title("Downhill Surf"))
	mv.add_child(_text("A slow, dreamy longboard ride down to the sea."))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.add_child(_text("Seed"))
	_seed_box = SpinBox.new()
	_seed_box.min_value = 0
	_seed_box.max_value = 999999
	_seed_box.custom_minimum_size = Vector2(160, 0)
	row.add_child(_seed_box)
	var dice := Button.new()
	dice.text = "Random"
	dice.pressed.connect(func(): _seed_box.value = randi() % 100000)
	row.add_child(dice)
	mv.add_child(row)
	var mrow := HBoxContainer.new()
	mrow.add_theme_constant_override("separation", 12)
	mrow.add_child(_text("Mountain"))
	_mountain = OptionButton.new()
	for name in ["Towering: big peak beside the road", "Long: 3x higher, longer road", "Steep: 3x higher, same road length"]:
		_mountain.add_item(name)
	_mountain.item_selected.connect(func(i: int) -> void: mountain_selected.emit(i))
	mrow.add_child(_mountain)
	mv.add_child(mrow)
	var go := Button.new()
	go.text = "Ride"
	go.custom_minimum_size = Vector2(0, 56)
	go.pressed.connect(func(): ride_requested.emit(int(_seed_box.value)))
	mv.add_child(go)
	mv.add_child(_text("Lean: A / D or Left / Right    Brake: S, Down or Space\nW or Up: push off when slow, tuck when rolling\nRun out onto the grass to stop and step off; W hops back on\nPhone: touch left / right to lean, middle low to brake, middle high to push\nC camera · R restart · N new seed · M mute · B blur · F3 info · Esc menu", 16))

	_loading = VBoxContainer.new()
	_loading.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_loading.position.y -= 120
	_loading.custom_minimum_size = Vector2(520, 0)
	_loading.position.x -= 260
	_loading_label = _text("")
	_loading_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_loading.add_child(_loading_label)
	_bar = ProgressBar.new()
	_bar.custom_minimum_size = Vector2(520, 14)
	_bar.show_percentage = false
	_loading.add_child(_bar)
	_loading.visible = false
	root.add_child(_loading)

	_finish = _card(root)
	var fv := _finish.get_child(0) as VBoxContainer
	fv.add_child(_title("Welcome to the seaside"))
	_finish.mouse_filter = Control.MOUSE_FILTER_STOP
	_finish_label = _text("")
	fv.add_child(_finish_label)
	var again := Button.new()
	again.text = "Ride again"
	again.pressed.connect(func(): ride_requested.emit(int(_seed_box.value)))
	fv.add_child(again)
	var other := Button.new()
	other.text = "New seed"
	other.pressed.connect(func(): new_seed_requested.emit())
	fv.add_child(other)
	_finish.visible = false
	# Off to the right, so the seafront stays in view as you coast along.
	_finish.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	_finish.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_finish.position.x -= 48.0

	_hint = Label.new()
	_hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint.position.y -= 70
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.add_theme_font_size_override("font_size", 22)
	_hint.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	root.add_child(_hint)
	_toast = Label.new()
	_toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast.position.y += 24
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.add_theme_font_size_override("font_size", 22)
	_toast.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	root.add_child(_toast)

	# A sky-coloured cover over everything while a world is being built.
	_cover = ColorRect.new()
	_cover.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cover.color = Color(0.45, 0.66, 0.9)
	_cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cover_title := _title("Downhill Surf")
	cover_title.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	cover_title.grow_horizontal = Control.GROW_DIRECTION_BOTH
	cover_title.grow_vertical = Control.GROW_DIRECTION_BOTH
	_cover.add_child(cover_title)
	root.add_child(_cover)
	root.move_child(_cover, _loading.get_index())

	_touch_hint = Control.new()
	_touch_hint.set_anchors_preset(Control.PRESET_FULL_RECT)
	_touch_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_touch_hint.visible = false
	_touch_hint.draw.connect(_draw_touch_hint)
	root.add_child(_touch_hint)


func _card(parent: Control) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.16, 0.3, 0.72)
	sb.set_corner_radius_all(18)
	sb.set_content_margin_all(28)
	p.add_theme_stylebox_override("panel", sb)
	p.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	p.grow_horizontal = Control.GROW_DIRECTION_BOTH
	p.grow_vertical = Control.GROW_DIRECTION_BOTH
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	p.add_child(v)
	parent.add_child(p)
	return p


func _title(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", 44)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l


func _text(t: String, size := 22) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	return l


func show_menu(seed: int, mountain := 0) -> void:
	_seed_box.value = seed
	_mountain.selected = mountain
	_menu.visible = true
	_finish.visible = false


func hide_cards() -> void:
	_menu.visible = false
	_finish.visible = false


func is_menu_open() -> bool:
	return _menu.visible or _finish.visible


## Fades in the ride's stats while the rider coasts on along the seafront.
func show_finish(stats: Dictionary) -> void:
	var seconds: float = stats.seconds
	_seed_box.value = stats.seed
	_finish_label.text = "Ride time   %d:%02d\nTop speed   %d km/h\nDistance    %.1f km, down from %d m\nStepped off  %d time%s\n%s mountain · seed %d" % [
		int(seconds) / 60, int(seconds) % 60, int(stats.top_kmh), stats.km, int(stats.drop),
		stats.step_offs, "" if stats.step_offs == 1 else "s", stats.mountain, stats.seed]
	_finish.visible = true
	_finish.modulate.a = 0.0
	create_tween().tween_property(_finish, "modulate:a", 1.0, 2.5).set_delay(0.6)


func set_loading(label: String, done: int, total: int) -> void:
	_loading.visible = total > 0 and done < total
	_loading_label.text = "%s…" % label
	_bar.max_value = maxi(total, 1)
	_bar.value = done


func hide_loading() -> void:
	_loading.visible = false


func set_corner(text: String) -> void:
	_corner.text = text


func set_debug(text: String) -> void:
	_debug.visible = debug_visible
	_debug.text = text


func show_cover(on: bool) -> void:
	_cover.visible = on


func set_hint(text: String) -> void:
	_hint.text = text


func toast(text: String) -> void:
	_toast.text = text
	_toast.modulate.a = 1.0
	_toast_time = 2.5


func _process(delta: float) -> void:
	if _toast_time > 0.0:
		_toast_time -= delta
		_toast.modulate.a = clampf(_toast_time, 0.0, 1.0)


func set_blur(amount: float) -> void:
	(blur.material as ShaderMaterial).set_shader_parameter("strength", amount)
	blur.visible = amount > 0.01


func _input(event: InputEvent) -> void:
	if is_menu_open():
		return
	if event is InputEventScreenTouch:
		_touch_hint.visible = true
		if event.pressed:
			_touches[event.index] = event.position / get_viewport().get_visible_rect().size
		else:
			_touches.erase(event.index)
		_update_touch()
	elif event is InputEventScreenDrag:
		_touches[event.index] = event.position / get_viewport().get_visible_rect().size
		_update_touch()


func _update_touch() -> void:
	var left := false
	var right := false
	var mid := false
	var top := false
	for p: Vector2 in _touches.values():
		if p.x < 0.33:
			left = true
		elif p.x > 0.67:
			right = true
		elif p.y < 0.55:
			top = true
		else:
			mid = true
	touch_lean = (1.0 if right else 0.0) - (1.0 if left else 0.0)
	touch_brake = 1.0 if mid or (left and right) else 0.0
	touch_push = 1.0 if top else 0.0
	if left and right:
		touch_lean = 0.0
	_touch_hint.queue_redraw()


func _draw_touch_hint() -> void:
	var size := _touch_hint.size
	var c := Color(1, 1, 1, 0.12)
	_touch_hint.draw_circle(Vector2(size.x * 0.12, size.y * 0.8), 60.0, c)
	_touch_hint.draw_circle(Vector2(size.x * 0.88, size.y * 0.8), 60.0, c)
	_touch_hint.draw_circle(Vector2(size.x * 0.5, size.y * 0.88), 44.0, c)
	_touch_hint.draw_circle(Vector2(size.x * 0.5, size.y * 0.3), 44.0, c)
