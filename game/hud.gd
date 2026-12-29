class_name Hud
extends CanvasLayer
## Pause menu, options, loading bar, finish card, debug readout, speed blur and touch
## controls.

signal resume_requested
signal restart_requested
signal new_seed_requested
signal title_requested

var blur: ColorRect
var touch_lean := 0.0
## Touch lean at a finger just off the middle of the screen, and how far out (0 = middle,
## 1 = edge) it reaches a full lean.
const TOUCH_LEAN_MIN := 0.25
const TOUCH_LEAN_FULL := 0.8
var _touch_lean_held := Vector2.ZERO # left, right
var touch_brake := 0.0
var touch_push := 0.0
var touch_drift := 0.0
var debug_visible := false

var _menu: PanelContainer
var _menu_info: Label
var _resume: Button
var _picks: Array[Button] = [] # restart and new seed, in the menu and on the finish card
var _options: OptionsMenu
var _loading: VBoxContainer
var _loading_label: Label
var _bar: ProgressBar
var _finish: PanelContainer
var _finish_values := {}
## The finish card's stats, in the order shown (two to a row), with their icons.
const FINISH_STATS := {
	"time": Glyph.Kind.CLOCK, "top": Glyph.Kind.SPEED, "km": Glyph.Kind.DISTANCE,
	"drop": Glyph.Kind.DROP, "step_offs": Glyph.Kind.STEP_OFF, "seed": Glyph.Kind.SEED,
}
## How big the finish card stays once it has tucked itself into the corner.
var finish_card_tucked := 0.715
var _finish_tween: Tween
var _finish_was := false
## Seconds the finish card stays big before it shrinks into the corner.
var finish_card_seconds := 7.0
var _corner: Label
var _debug: Label
## The speedometer: a SpeedDial3D (or any 3D scene, or a 2D Control). See use_dial().
var _dial: Node
var _dial_box: Control
var _dial_view: SubViewport
var _dial_cam: Camera3D
var _dial_env: Environment
var _root: Control
## The 3D dial lives on its own render layer, far above the world, seen by its own camera
## in a little viewport: it shares the world's sun, and copies its sky light every frame.
const DIAL_LAYER := 20
const DIAL_SPOT := Vector3(0.0, 6000.0, 0.0)
## A slight turn of the 3D dial (degrees: yaw, pitch) so it catches the light like an object.
var dial_tilt := Vector2(-14.0, 8.0)
## How much brighter than the world's sky light the dial's shade is.
var dial_fill := 1.5
var _touch_hint: Control
var _touches := {} # touch index -> [zone, position]
var _touch_held := {}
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
	_root = root

	_debug = Label.new()
	_debug.position = Vector2(18, 172)
	_debug.add_theme_font_size_override("font_size", 16)
	_debug.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	_debug.visible = false
	root.add_child(_debug)

	_menu = _card(root)
	var mv := _menu.get_child(0) as VBoxContainer
	mv.add_child(_title("Paused"))
	_menu_info = _text("", 18)
	_menu_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mv.add_child(_menu_info)
	_resume = Ui.button("Resume", func() -> void: resume_requested.emit(), 54.0)
	mv.add_child(_resume)
	_picks = [Ui.button("Restart this ride", func() -> void: restart_requested.emit(), 46.0),
			Ui.button("New seed", func() -> void: new_seed_requested.emit(), 46.0),
			_icon_button(Glyph.Kind.REPLAY, func() -> void: restart_requested.emit()),
			_icon_button(Glyph.Kind.DICE, func() -> void: new_seed_requested.emit())]
	mv.add_child(_picks[0])
	mv.add_child(_picks[1])
	mv.add_child(Ui.button("Options", func() -> void:
		_menu.visible = false
		_options.visible = true, 46.0))
	mv.add_child(Ui.button("Title screen", func() -> void: title_requested.emit(), 46.0))
	mv.add_child(_text("Lean: A / D or Left / Right    Brake: S, Down or Space\nW or Up: push off when slow, tuck when rolling    Hold Ctrl (pad LB / RB) to drift\nRun out onto the grass to stop and step off; W hops back on\nTouch: hold the left / right half to lean, brake (down arrow) and push (up arrow) in the bottom corners, drift above the brake\nC camera · R restart · N new seed · M mute · B blur · F3 info · Esc menu", 16))
	_menu.visible = false
	_menu.custom_minimum_size = Vector2(560, 0)
	_options = OptionsMenu.new()
	_options.visible = false
	root.add_child(_options)
	_options.closed.connect(func() -> void:
		_options.visible = false
		_menu.visible = true
		_resume.grab_focus())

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
	_finish.mouse_filter = Control.MOUSE_FILTER_STOP
	# No words, so nothing to translate: an icon and a number for each stat, icon buttons.
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 12)
	fv.add_child(grid)
	for k: String in FINISH_STATS:
		grid.add_child(Glyph.make(FINISH_STATS[k], 34.0))
		var l := _text("", 26)
		l.custom_minimum_size = Vector2(120, 0)
		_finish_values[k] = l
		grid.add_child(l)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 14)
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	fv.add_child(buttons)
	buttons.add_child(_picks[2])
	buttons.add_child(_picks[3])
	buttons.add_child(_icon_button(Glyph.Kind.HOME, func() -> void: title_requested.emit()))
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


func _icon_button(k: Glyph.Kind, on_press: Callable) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(96, 68)
	b.pressed.connect(on_press)
	var g := Glyph.make(k, 40.0)
	g.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b.add_child(g)
	return b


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


## The pause menu; `info` is a line about this ride (seed, mountain, music...).
func show_menu(info: String) -> void:
	_menu_info.text = info
	_finish_was = _finish.visible or _finish_was
	_menu.visible = true
	_options.visible = false
	_finish.visible = false
	_resume.grab_focus.call_deferred()


## Riding along with a friend, who picks the next ride: the buttons for that go away.
func set_follows(on: bool) -> void:
	for b in _picks:
		b.visible = not on


func hide_cards() -> void:
	_menu.visible = false
	_options.visible = false
	_finish.visible = false
	_finish_was = false
	if _finish_tween != null:
		_finish_tween.kill()


## Close the pause menu, bringing back the finish card if it was up.
func close_menu() -> void:
	_menu.visible = false
	_options.visible = false
	_finish.visible = _finish_was


func is_paused() -> bool:
	return _menu.visible or _options.visible


## Esc in the options: back to the pause menu.
func back() -> bool:
	if _options.visible:
		_options.closed.emit()
		return true
	return false


func is_menu_open() -> bool:
	return _menu.visible or _finish.visible or _options.visible


## Fades in the ride's stats while the rider coasts on along the seafront.
func show_finish(stats: Dictionary) -> void:
	var seconds: float = stats.seconds
	_finish_values.time.text = "%d:%02d" % [int(seconds / 60.0), int(seconds) % 60]
	_finish_values.top.text = "%d km/h" % int(stats.top_kmh)
	_finish_values.km.text = "%.1f km" % stats.km
	_finish_values.drop.text = "%d m" % int(stats.drop)
	_finish_values.step_offs.text = str(stats.step_offs)
	_finish_values.seed.text = str(stats.seed)
	_finish.visible = true
	_finish.modulate.a = 0.0
	_finish.scale = Vector2.ONE
	_finish.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	_finish.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_finish.position.x -= 48.0
	if _finish_tween != null:
		_finish_tween.kill()
	_finish_tween = create_tween()
	_finish_tween.tween_property(_finish, "modulate:a", 1.0, 2.5).set_delay(0.6)
	# After a while, tuck it small into the top right corner, out of the view.
	_finish_tween.tween_callback(_tuck_finish).set_delay(finish_card_seconds)


func _tuck_finish() -> void:
	_finish.pivot_offset = Vector2(_finish.size.x, 0.0)
	var right := get_viewport().get_visible_rect().size.x - 24.0
	_finish_tween = create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_finish_tween.tween_property(_finish, "scale", Vector2.ONE * finish_card_tucked, 1.6)
	_finish_tween.tween_property(_finish, "position", Vector2(right - _finish.size.x, 24.0), 1.6)


func set_loading(_label: String, done: int, total: int) -> void:
	_loading.visible = total > 0 and done < total
	_loading_label.text = "" # just the bar: no words to translate
	_bar.max_value = maxi(total, 1)
	_bar.value = done


func hide_loading() -> void:
	_loading.visible = false


func set_corner(text: String) -> void:
	_corner.text = text


## The speed dial: shown while riding (speed in km/h), hidden with a negative speed.
func set_speed(kmh: float) -> void:
	if _dial == null:
		use_dial(null)
	var on := kmh >= 0.0
	if _dial_box.visible != on:
		_dial_box.visible = on
		if _dial_view != null:
			_dial_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	if "kmh" in _dial:
		_dial.set("kmh", maxf(kmh, 0.0))


## How rough the ride is (0 to 1): the dial's needle jitters with it.
func set_rough(amount: float) -> void:
	if _dial != null and "jitter" in _dial:
		_dial.set("jitter", amount)


## Puts the speed dial scene up in the top-left corner: a 3D scene (PropSet `speed_dial`,
## or game/speed_dial_3d.tscn when null) lit by the world, or a 2D Control shown as it is.
func use_dial(scene: PackedScene) -> void:
	if _dial_box != null:
		_dial_box.queue_free()
	_dial_view = null
	_dial_cam = null
	if scene == null:
		scene = load("res://game/speed_dial_3d.tscn")
	_dial = scene.instantiate()
	var spot := Rect2(16, 12, 150, 150)
	if _dial is Control:
		_dial_box = _dial as Control
		_dial_box.position = spot.position
		_dial_box.size = spot.size
		_dial_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_dial_box.visible = false
		_root.add_child(_dial_box)
		return
	# Rendered at twice its size on screen, so it stays crisp when the window is scaled up.
	_dial_view = SubViewport.new()
	_dial_view.size = Vector2i(320, 320)
	_dial_view.transparent_bg = true
	_dial_view.msaa_3d = Viewport.MSAA_DISABLED if GameSettings.phone() or Quality.light else Viewport.MSAA_4X
	_dial_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_dial_env = Environment.new()
	_dial_env.background_mode = Environment.BG_CLEAR_COLOR
	_dial_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_dial_cam = Camera3D.new()
	_dial_cam.fov = 30.0
	_dial_cam.near = 0.5
	_dial_cam.far = 10.0
	_dial_cam.cull_mask = 1 << (DIAL_LAYER - 1)
	_dial_cam.environment = _dial_env
	_dial_view.add_child(_dial_cam)
	_dial_view.add_child(_dial)
	if _dial is Node3D:
		(_dial as Node3D).position = DIAL_SPOT
	_dial_layer(_dial)
	_dial.child_entered_tree.connect(func(_n: Node) -> void: _dial_layer.call_deferred(_dial))
	var tex := TextureRect.new()
	tex.texture = _dial_view.get_texture()
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex.position = spot.position
	tex.size = spot.size
	tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tex.visible = false
	tex.add_child(_dial_view)
	_dial_box = tex
	_root.add_child(tex)
	_dial_cam.current = true


func _dial_layer(n: Node) -> void:
	if n is VisualInstance3D:
		(n as VisualInstance3D).layers = 1 << (DIAL_LAYER - 1)
	for c in n.get_children(true):
		_dial_layer(c)


## While loading, draws the 3D dial out of sight, so that its shaders are made before the ride.
func warm_dial(on: bool) -> void:
	if _dial_view == null or _dial_box.visible:
		return
	if on:
		_place_dial(true)
	_dial_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED


## Turns the 3D dial with the view, so the sun moves across it as you ride round bends, and
## gives it the world's current sky light.
func _place_dial(hidden := false) -> void:
	if _dial_cam == null or not (_dial_box.visible or hidden):
		return
	var view := get_viewport().get_camera_3d()
	if view == null:
		return
	var b := view.global_transform.basis.orthonormalized()
	_dial_cam.global_transform = Transform3D(b, DIAL_SPOT + b.z * 2.3)
	if _dial is Node3D:
		var tilt := Basis(Vector3.UP, deg_to_rad(dial_tilt.x)) * Basis(Vector3.RIGHT, deg_to_rad(dial_tilt.y))
		(_dial as Node3D).global_transform = Transform3D(b * tilt, DIAL_SPOT)
	var env := view.get_world_3d().environment if view.get_world_3d() != null else null
	if env != null:
		_dial_env.ambient_light_color = env.ambient_light_color
		# A little brighter than the world's, so the dial still reads when it is in shade.
		_dial_env.ambient_light_energy = env.ambient_light_energy * dial_fill + 0.1
		_dial_env.tonemap_mode = env.tonemap_mode
		_dial_env.tonemap_exposure = env.tonemap_exposure
		_dial_env.tonemap_white = env.tonemap_white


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
	_process_touch_visibility()
	_place_dial()
	if _toast_time > 0.0:
		_toast_time -= delta
		_toast.modulate.a = clampf(_toast_time, 0.0, 1.0)


func set_blur(amount: float) -> void:
	(blur.material as ShaderMaterial).set_shader_parameter("strength", amount)
	blur.visible = amount > 0.01


func _input(event: InputEvent) -> void:
	if is_menu_open() or not GameSettings.touch_shown():
		if not _touches.is_empty():
			_touches.clear()
			_update_touch()
		return
	var view := get_viewport().get_visible_rect().size
	if event is InputEventScreenTouch:
		if event.pressed:
			var zone := _zone_at(event.position, view)
			_touches[event.index] = [zone, event.position]
			if zone == "pause" or zone == "camera":
				_tap_action(zone)
		else:
			_touches.erase(event.index)
		_update_touch()
	elif event is InputEventScreenDrag and _touches.has(event.index):
		var t: Array = _touches[event.index]
		if t[0] == "left" or t[0] == "right":
			t[0] = "left" if event.position.x < view.x * 0.5 else "right"
		t[1] = event.position
		_update_touch()


## The on-screen buttons, in pixels: [centre, radius].
func _buttons(view: Vector2) -> Dictionary:
	var big := clampf(view.y * 0.13, 56.0, 130.0)
	var small := clampf(view.y * 0.045, 24.0, 44.0)
	return {
		"brake": [Vector2(big * 1.35, view.y - big * 1.35), big],
		"push": [Vector2(view.x - big * 1.35, view.y - big * 1.35), big],
		"drift": [Vector2(big * 1.35, view.y - big * 1.35 - big * 1.95), big * 0.7],
		"pause": [Vector2(view.x * 0.5 - small * 1.4, small * 1.6), small],
		"camera": [Vector2(view.x * 0.5 + small * 1.4, small * 1.6), small],
	}


func _zone_at(p: Vector2, view: Vector2) -> String:
	var b := _buttons(view)
	for k: String in b:
		var c: Vector2 = b[k][0]
		if p.distance_to(c) < float(b[k][1]) * 1.15:
			return k
	return "left" if p.x < view.x * 0.5 else "right"


func _tap_action(action: String) -> void:
	for pressed: bool in [true, false]:
		var e := InputEventAction.new()
		e.action = action
		e.pressed = pressed
		Input.parse_input_event(e)


func _update_touch() -> void:
	var held := {}
	for t: Array in _touches.values():
		held[t[0]] = true
	# Lean by how far out the finger is: slight near the middle of the screen, full towards
	# the edge (slide sideways to lean more or less).
	var view := get_viewport().get_visible_rect().size
	var lean_l := 0.0
	var lean_r := 0.0
	for t: Array in _touches.values():
		if t[0] == "left":
			lean_l = maxf(lean_l, touch_lean_amount(t[1], view))
		elif t[0] == "right":
			lean_r = maxf(lean_r, touch_lean_amount(t[1], view))
	touch_lean = lean_r - lean_l
	_touch_lean_held = Vector2(lean_l, lean_r)
	touch_brake = 1.0 if held.has("brake") else 0.0
	touch_push = 1.0 if held.has("push") else 0.0
	touch_drift = 1.0 if held.has("drift") else 0.0
	_touch_held = held
	_touch_hint.queue_redraw()


## How hard a finger at `p` leans: from `TOUCH_LEAN_MIN` just off the middle of the screen
## to 1 at `TOUCH_LEAN_FULL` of the way out to the edge.
static func touch_lean_amount(p: Vector2, view: Vector2) -> float:
	var out := absf(p.x - view.x * 0.5) / maxf(view.x * 0.5, 1.0)
	var t := clampf(inverse_lerp(0.04, TOUCH_LEAN_FULL, out), 0.0, 1.0)
	return lerpf(TOUCH_LEAN_MIN, 1.0, t)


## Steering from tilting the phone (when that option is on), -1..1.
func tilt_lean() -> float:
	if not GameSettings.tilt_steering or not GameSettings.touch_shown():
		return 0.0
	var g := Input.get_accelerometer()
	if g == Vector3.ZERO:
		return 0.0
	# Sideways tilt of a landscape phone: the gravity's share across the screen.
	var across := clampf(g.x / maxf(g.length(), 0.001), -1.0, 1.0)
	var t := asin(across) / deg_to_rad(25.0) # about 25 degrees for a full lean
	if absf(t) < 0.08:
		return 0.0
	return clampf(t, -1.0, 1.0)


func _draw_touch_hint() -> void:
	var view := _touch_hint.size
	var b := _buttons(view)
	for k: String in b:
		var c: Vector2 = b[k][0]
		var r: float = b[k][1]
		var on := _touch_held.has(k)
		_touch_hint.draw_circle(c, r, Color(1, 1, 1, 0.28 if on else 0.13))
		_touch_hint.draw_arc(c, r, 0.0, TAU, 48, Color(1, 1, 1, 0.5), 2.0, true)
		# Icons, not words: down arrow = brake, up arrow = push off / tuck.
		var icon: int = {"brake": Glyph.Kind.DOWN, "push": Glyph.Kind.UP, "drift": Glyph.Kind.DRIFT, "pause": Glyph.Kind.PAUSE, "camera": Glyph.Kind.CAMERA}[k]
		var half := r * (0.5 if r > 50.0 else 0.62)
		Glyph.draw_icon(_touch_hint, icon, Rect2(c - Vector2(half, half), Vector2(half, half) * 2.0), Color(1, 1, 1, 0.85), maxf(2.0, r * 0.05))
	# The two lean halves: three soft chevrons on each side, from the middle outwards, that
	# light up as far as you are leaning (press further out to lean harder).
	for side: float in [-1.0, 1.0]:
		var amount := _touch_lean_held.x if side < 0.0 else _touch_lean_held.y
		var cy := view.y * 0.55
		for k in 3:
			var cx := view.x * (0.5 + side * (0.16 + 0.13 * float(k)))
			var s := view.y * (0.035 + 0.01 * float(k))
			var lit: bool = amount > 0.0 and amount >= [0.0, 0.5, 0.85][k]
			var col := Color(1, 1, 1, 0.38 if lit else 0.12)
			_touch_hint.draw_polyline(PackedVector2Array([Vector2(cx - side * s * 0.5, cy - s), Vector2(cx + side * s * 0.5, cy), Vector2(cx - side * s * 0.5, cy + s)]), col, 4.0, true)


func _process_touch_visibility() -> void:
	var want := GameSettings.touch_shown() and not is_menu_open() and not _cover.visible
	if _touch_hint.visible != want:
		_touch_hint.visible = want
		_touch_hint.queue_redraw()
