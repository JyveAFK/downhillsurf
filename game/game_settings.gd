extends Node
## Settings that last between sessions (volumes, controls, camera, look), saved to
## user://settings.cfg, and the choices for the next ride (seed, mountain, path, time of
## day), which the title screen sets and Main reads. Registered as the GameSettings autoload.

signal changed

enum Mountain { TOWERING, LONG, STEEP, ALPINE }
enum Bends { TWISTY, FLOWING, LONG_RUNS }
enum Weather { CLEAR, FROSTY, ICY }
enum PathWidth { THIN, MEDIUM, WIDE }
enum TimeOfDay { MORNING, AFTERNOON, MAGIC_HOUR, NIGHT, SUNSET_RIDE }
enum Detail { LOW, MEDIUM, HIGH, PHONE }
enum Forest { NORMAL, THICK }
enum Touch { AUTO, ON, OFF }
enum Edges { AUTO, ON, OFF }

const MOUNTAIN_NAMES := ["Towering", "Long", "Steep", "Alpine"]
const BENDS_NAMES := ["Twisty", "Flowing", "Long runs"]
## Soft top speed for each kind of road, in km/h (times Main.top_speed_kmh / 70).
const BENDS_TOP_KMH := [70.0, 90.0, 120.0]
const WEATHER_NAMES := ["Clear", "Frosty", "Icy"]
const PATH_NAMES := ["Thin path", "Medium road", "Wide road"]
const TIME_NAMES := ["Morning", "Afternoon", "Magic hour", "Moonlit night", "Sunset ride"]
const CAMERA_NAMES := ["Close", "Wide in hairpins", "Very close", "Tight"]
const DETAIL_NAMES := ["Low", "Medium", "High", "Phone"]
const FOREST_NAMES := ["Normal", "Twice the trees"]
## How many trees, times the usual, for each Forest.
const FOREST_AMOUNT := [1.0, 2.0]
const EDGES_NAMES := ["Auto", "On", "Off"]
## Choices for Sharpness, in percent (0 = automatic).
const SHARPNESS_CHOICES := [0, 100, 85, 70, 50]
const SHARPNESS_NAMES := ["Auto", "100%", "85%", "70%", "50%"]
const TOUCH_NAMES := ["Auto (touch screens)", "Always on", "Off"]
## Actions the player can rebind, with their names on the options screen.
const ACTIONS := {
	"lean_left": "Lean left", "lean_right": "Lean right", "brake": "Brake",
	"push": "Push off / tuck", "drift": "Drift (hold)", "camera": "Change camera", "pause": "Menu",
}
const BUSES := ["Music", "Wind", "Surf"]
const PATH := "user://settings.cfg"
## Bumped when a default changes that saved settings should pick up once: a file saved by an
## older version gets the new defaults for those (see load_settings), then keeps your changes.
const SETTINGS_VERSION := 5
const INSTRUMENT_NAMES := ["Felt piano", "Electric piano", "Soft marimba", "Breathy flute", "Music box"]

# --- Kept between sessions ---
var volume := {"Master": 0.9, "Music": 0.7, "Wind": 0.8, "Surf": 0.8}
var camera_style := 3 # Tight
## Metres from the rider's head to the camera as it circles you at the end.
var end_camera_distance := 4.5
const END_CAMERA_RANGE := Vector2(1.2, 14.0)
## Soft background blur (depth of field) when the end camera is close.
var depth_blur := true
var speed_blur := false
var detail: int = Detail.MEDIUM
## Distant trees as imposters (see TreeField) instead of full models. Changes at once.
var tree_imposters := true
## How many trees stand on the hills. Changes on the next ride.
var forest: int = Forest.NORMAL
var fullscreen := false
## Lets Quality draw less when the frame rate drops, and more again when there is time to spare.
var auto_quality := true
## Percent of the screen's pixels across that the 3D world is drawn at, or 0: Quality picks.
var sharpness := 0
## Multisampling. Auto: Quality picks.
var smooth_edges: int = Edges.AUTO
## On-screen touch controls: Auto shows them only on a touch screen (phone, tablet, or a
## phone or tablet's browser), never on a plain desktop.
var touch_controls: int = Touch.AUTO
## Steer by tilting the phone (touch devices; in a browser it needs https, and iPhones ask
## for permission).
var tilt_steering := false
## The music's lead instrument (INSTRUMENT_NAMES), or -1: each seed picks its own.
var music_instrument := -1

# --- The next ride ---
## Set from the date and time at launch (launch_seed), then one on each time the title
## screen comes back.
var ride_seed := 2026
## How many times the title screen has opened since launch (not saved).
var title_visits := 0
var mountain: int = Mountain.TOWERING
var path_width: int = PathWidth.MEDIUM
var time_of_day: int = TimeOfDay.AFTERNOON
## Twisty (the classic), Flowing (fewer, wider bends) or Long runs (long fast stretches).
var bends: int = Bends.TWISTY
## Clear: ice only high up, above the snow line. Frosty: icy patches anywhere. Icy: lots.
var weather: int = Weather.CLEAR

## Demo mode: the next ride rides itself until the player touches a control. Set by the
## title screen after a minute with no input; not saved.
var demo := false
## Seconds with no input before the title screen starts a demo ride, and before the end of
## a ride moves on to the next seed and time of day.
const IDLE_SECONDS := 60.0
## The order the times of day come round in, ride after ride, when left to loop.
const TIME_CYCLE := [TimeOfDay.MORNING, TimeOfDay.AFTERNOON, TimeOfDay.SUNSET_RIDE, TimeOfDay.MAGIC_HOUR, TimeOfDay.NIGHT]

var _default_events := {}


func _ready() -> void:
	_add_action("camera", [KEY_C], [JOY_BUTTON_Y])
	_add_action("pause", [KEY_ESCAPE], [JOY_BUTTON_START])
	_add_action("drift", [KEY_CTRL], [JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER])
	for a in ACTIONS:
		_default_events[a] = InputMap.action_get_events(a).duplicate()
	_make_buses()
	_start_light()
	load_settings()
	# Every launch starts on a fresh seed: the date and time, MMDDHHmm (local time).
	ride_seed = launch_seed()
	apply()


## A phone's or a web build's first run starts with less to draw (saved settings win).
func _start_light() -> void:
	if Quality.light:
		detail = Quality.web_detail
		tree_imposters = Quality.web_imposters
	if OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios"):
		detail = Detail.PHONE


## The seed for a fresh launch: today's month, day, hour and minute, as MMDDHHmm.
static func launch_seed() -> int:
	var t := Time.get_datetime_dict_from_system()
	return int("%02d%02d%02d%02d" % [t.month, t.day, t.hour, t.minute])


## Tree and grass amount for the detail setting.
func detail_factor() -> float:
	return [0.5, 1.0, 1.35, 0.3][detail]


## True when the on-screen touch controls should show.
func touch_shown() -> bool:
	if touch_controls == Touch.ON:
		return true
	return touch_controls == Touch.AUTO and DisplayServer.is_touchscreen_available()


## The Phone detail preset turns off the heavier effects.
func phone() -> bool:
	return detail == Detail.PHONE


func speed_blur_on() -> bool:
	return speed_blur and not phone()


func depth_blur_on() -> bool:
	return depth_blur and not phone()


func apply() -> void:
	for bus: String in volume:
		var i := AudioServer.get_bus_index(bus)
		if i >= 0:
			var v: float = volume[bus]
			AudioServer.set_bus_volume_db(i, linear_to_db(maxf(v, 0.0001)))
			AudioServer.set_bus_mute(i, v <= 0.001)
	if not OS.has_feature("web") and DisplayServer.get_name() != "headless":
		var want := DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
		if DisplayServer.window_get_mode() != want:
			DisplayServer.window_set_mode(want)
	Quality.refresh()
	changed.emit()


func save_settings() -> void:
	var cf := ConfigFile.new()
	cf.set_value("meta", "version", SETTINGS_VERSION)
	cf.set_value("audio", "instrument", music_instrument)
	for bus: String in volume:
		cf.set_value("volume", bus, volume[bus])
	cf.set_value("view", "camera_style", camera_style)
	cf.set_value("view", "end_camera_distance", end_camera_distance)
	cf.set_value("view", "depth_blur", depth_blur)
	cf.set_value("controls_touch", "mode", touch_controls)
	cf.set_value("controls_touch", "tilt", tilt_steering)
	cf.set_value("view", "speed_blur", speed_blur)
	cf.set_value("view", "detail", detail)
	cf.set_value("view", "tree_imposters", tree_imposters)
	cf.set_value("view", "forest", forest)
	cf.set_value("view", "fullscreen", fullscreen)
	cf.set_value("view", "auto_quality", auto_quality)
	cf.set_value("view", "sharpness", sharpness)
	cf.set_value("view", "smooth_edges", smooth_edges)
	cf.set_value("ride", "seed", ride_seed)
	cf.set_value("ride", "mountain", mountain)
	cf.set_value("ride", "path_width", path_width)
	cf.set_value("ride", "time_of_day", time_of_day)
	cf.set_value("ride", "bends", bends)
	cf.set_value("ride", "weather", weather)
	for a in ACTIONS:
		cf.set_value("controls", a, InputMap.action_get_events(a))
	cf.save(PATH)


func load_settings() -> void:
	var cf := ConfigFile.new()
	if cf.load(PATH) != OK:
		return
	for bus: String in volume:
		volume[bus] = float(cf.get_value("volume", bus, volume[bus]))
	camera_style = int(cf.get_value("view", "camera_style", camera_style))
	depth_blur = bool(cf.get_value("view", "depth_blur", depth_blur))
	touch_controls = clampi(int(cf.get_value("controls_touch", "mode", touch_controls)), 0, 2)
	tilt_steering = bool(cf.get_value("controls_touch", "tilt", tilt_steering))
	end_camera_distance = clampf(float(cf.get_value("view", "end_camera_distance", end_camera_distance)), END_CAMERA_RANGE.x, END_CAMERA_RANGE.y)
	speed_blur = bool(cf.get_value("view", "speed_blur", speed_blur))
	detail = int(cf.get_value("view", "detail", detail))
	tree_imposters = bool(cf.get_value("view", "tree_imposters", tree_imposters))
	forest = clampi(int(cf.get_value("view", "forest", forest)), 0, FOREST_NAMES.size() - 1)
	fullscreen = bool(cf.get_value("view", "fullscreen", fullscreen))
	auto_quality = bool(cf.get_value("view", "auto_quality", auto_quality))
	sharpness = int(cf.get_value("view", "sharpness", sharpness))
	if not sharpness in SHARPNESS_CHOICES:
		sharpness = 0
	smooth_edges = clampi(int(cf.get_value("view", "smooth_edges", smooth_edges)), 0, EDGES_NAMES.size() - 1)
	ride_seed = int(cf.get_value("ride", "seed", ride_seed))
	mountain = int(cf.get_value("ride", "mountain", mountain))
	path_width = int(cf.get_value("ride", "path_width", path_width))
	time_of_day = int(cf.get_value("ride", "time_of_day", time_of_day))
	mountain = clampi(mountain, 0, MOUNTAIN_NAMES.size() - 1)
	bends = clampi(int(cf.get_value("ride", "bends", bends)), 0, BENDS_NAMES.size() - 1)
	weather = clampi(int(cf.get_value("ride", "weather", weather)), 0, WEATHER_NAMES.size() - 1)
	music_instrument = clampi(int(cf.get_value("audio", "instrument", music_instrument)), -1, INSTRUMENT_NAMES.size() - 1)
	if int(cf.get_value("meta", "version", 1)) < 2:
		# Saved before these defaults changed: take them now (once), as a new player would.
		speed_blur = false
		camera_style = 3 # Tight
		path_width = PathWidth.MEDIUM
	if int(cf.get_value("meta", "version", 1)) < 3:
		music_instrument = -1 # each seed now picks its own instrument
	if int(cf.get_value("meta", "version", 1)) < 4:
		_start_light() # web builds now start with less to draw
	if int(cf.get_value("meta", "version", 1)) < 5 and not Quality.light:
		tree_imposters = true # faster on the desktop too (web builds had their own default already)
	for a in ACTIONS:
		var events = cf.get_value("controls", a, null) if cf.has_section_key("controls", a) else null
		if events is Array and not events.is_empty():
			InputMap.action_erase_events(a)
			for e in events:
				if e is InputEvent:
					InputMap.action_add_event(a, e)


## Replace the keyboard (or pad) binding of an action with `event`, keeping the other kind.
func rebind(action: String, event: InputEvent) -> void:
	var pad := event is InputEventJoypadButton or event is InputEventJoypadMotion
	for e in InputMap.action_get_events(action):
		var e_pad := e is InputEventJoypadButton or e is InputEventJoypadMotion
		if e_pad == pad:
			InputMap.action_erase_event(action, e)
	InputMap.action_add_event(action, event)


func next_time(t: int) -> int:
	var i := TIME_CYCLE.find(t)
	return TIME_CYCLE[(i + 1) % TIME_CYCLE.size()]


## True for an input event that means someone is playing (not the mouse resting, nor a
## stick drifting near its centre).
func is_player_input(event: InputEvent) -> bool:
	if event is InputEventKey or event is InputEventMouseButton or event is InputEventJoypadButton:
		return event.is_pressed()
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		return true
	if event is InputEventMouseMotion:
		return (event as InputEventMouseMotion).relative.length() > 2.0
	if event is InputEventJoypadMotion:
		return absf((event as InputEventJoypadMotion).axis_value) > 0.35
	return false


func reset_controls() -> void:
	for a in ACTIONS:
		InputMap.action_erase_events(a)
		for e in _default_events[a]:
			InputMap.action_add_event(a, e)


## Readable names of an action's bindings, e.g. "A, Left, Pad stick".
func binding_text(action: String) -> String:
	var parts := []
	for e in InputMap.action_get_events(action):
		if e is InputEventKey:
			var code: int = e.physical_keycode if e.physical_keycode != 0 else e.keycode
			parts.append(OS.get_keycode_string(code))
		elif e is InputEventJoypadButton:
			var names := {0: "A", 1: "B", 2: "X", 3: "Y", 4: "Back", 5: "Guide", 6: "Start", 7: "L3", 8: "R3", 9: "LB", 10: "RB", 11: "Up", 12: "Down", 13: "Left", 14: "Right"}
			parts.append("Pad %s" % names.get(e.button_index, str(e.button_index)))
		elif e is InputEventJoypadMotion:
			parts.append("Pad trigger" if e.axis >= 4 else "Pad stick")
	return ", ".join(parts)


func _add_action(action: String, keys: Array, buttons: Array) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action, 0.2)
	for k: int in keys:
		var e := InputEventKey.new()
		e.physical_keycode = k as Key
		InputMap.action_add_event(action, e)
	for b: int in buttons:
		var j := InputEventJoypadButton.new()
		j.button_index = b as JoyButton
		InputMap.action_add_event(action, j)


func _make_buses() -> void:
	for bus: String in BUSES:
		if AudioServer.get_bus_index(bus) >= 0:
			continue
		AudioServer.add_bus()
		var i := AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, bus)
		AudioServer.set_bus_send(i, "Master")
		if bus == "Music":
			var lp := AudioEffectLowPassFilter.new()
			lp.cutoff_hz = 20000.0
			AudioServer.add_bus_effect(i, lp)
			var reverb := AudioEffectReverb.new()
			reverb.room_size = 0.9
			reverb.damping = 0.35
			reverb.wet = 0.5
			reverb.dry = 0.75
			reverb.spread = 1.0
			AudioServer.add_bus_effect(i, reverb)
