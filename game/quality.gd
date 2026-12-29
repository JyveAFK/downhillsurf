extends Node
## How finely the game is drawn, and the web build's own settings. Registered as the Quality
## autoload (before GameSettings, which asks it for the web build's defaults).
##
## Automatic quality: while you ride it watches the frame rate and walks up and down LADDER to
## hold `target_fps`. Speed comes before looks: it steps down within a second or so, several
## steps at once when far off, and climbs back only after a good while of steady frames, waiting
## longer each time a climb turns out to be too much. What you pick yourself in the options
## (Sharpness, Smooth edges) stays as you set it.
##
## The web build's settings are the Web Build group on Main (game/main.tscn), read from the saved
## scene, so that the title screen has them too.

## The quality has changed: whoever draws something that depends on it looks again.
signal changed

## Each step draws less than the one before. sharp: share of the screen's pixels across that the
## 3D world is drawn at. edges: multisampling. sun: how far the sun's shadows reach, in metres
## (0 = none). far: how far trees and plants are drawn, times the usual. clouds: how many.
const LADDER: Array[Dictionary] = [
	{"sharp": 1.0, "edges": Viewport.MSAA_4X, "sun": 110.0, "far": 1.0, "clouds": 1.0, "glow": true},
	{"sharp": 1.0, "edges": Viewport.MSAA_2X, "sun": 80.0, "far": 1.0, "clouds": 1.0, "glow": true},
	{"sharp": 0.9, "edges": Viewport.MSAA_DISABLED, "sun": 60.0, "far": 0.85, "clouds": 1.0, "glow": true},
	{"sharp": 0.8, "edges": Viewport.MSAA_DISABLED, "sun": 60.0, "far": 0.7, "clouds": 0.8, "glow": false},
	{"sharp": 0.7, "edges": Viewport.MSAA_DISABLED, "sun": 0.0, "far": 0.55, "clouds": 0.7, "glow": false},
	{"sharp": 0.6, "edges": Viewport.MSAA_DISABLED, "sun": 0.0, "far": 0.45, "clouds": 0.6, "glow": false},
	{"sharp": 0.5, "edges": Viewport.MSAA_DISABLED, "sun": 0.0, "far": 0.35, "clouds": 0.5, "glow": false},
]

const SETTLE := 0.5 ## Seconds not measured after a change.
const WINDOW := 1.0 ## Seconds of frames for each decision.
const ENOUGH := 0.92 ## This share of the target counts as holding it.
const CLIMB_WAIT := 8.0 ## Seconds of steady frames before trying a better step.
const CLIMB_WAIT_MOST := 120.0
const WORTH_IT := 1.07 ## A whole way down must speed it up this much, or it is undone.

## The web build's settings are in use (see Main's `web_build`).
var light := false
## The renderer that web builds use. There the sun casts no real shadows: it adds the light of a
## sun with shadows on top of the finished colours, which washes everything out.
var compatibility := false
## Where on LADDER it is now.
var step := 0
## The last frame rate measured.
var fps := 0.0

# From Main (see _read_main).
var target_fps := 60.0
var lowest_sharpness := 0.5
var web_detail := 0
var web_smooth_edges := false
var web_imposters := true

## False holds the step (--quality=N, and test stills).
var _automatic := true
var _first := 0
var _can_climb := true
var _watched := false # asked to measure this frame
var _last := 0
var _skip := 0.0
var _frames := PackedFloat32Array() # seconds each
var _time := 0.0
var _steady := 0.0
var _climb_wait := CLIMB_WAIT
var _climbed := false # the last change was up, and has not proved itself yet
var _fall_step := -1 # where the way down began, and how fast it was there
var _fall_fps := 0.0
var _no_use := 0.0 # drawing less didn't help (something else limits it): the frame rate then


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	compatibility = RenderingServer.get_current_rendering_method() == "gl_compatibility"
	_read_main()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--web="):
			light = arg.get_slice("=", 1) == "yes"
	step = _first if light else 0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--quality="): # "auto", or a step to stay on
			var v := arg.get_slice("=", 1)
			_automatic = v == "auto"
			if v.is_valid_int():
				step = clampi(int(v), 0, LADDER.size() - 1)
		elif arg.begins_with("--tour=") or arg.begins_with("--shots="):
			_automatic = false
	_first = step
	_apply.call_deferred()
	if light or compatibility:
		print("[Quality] web settings %s, starting on step %d of %d" % ["on" if light else "off", step, LADDER.size() - 1])


## The Web Build group as saved in main.tscn (or its defaults in main.gd).
func _read_main() -> void:
	# (Made but never put in the tree, so it starts nothing. An exported game can't look up a
	# script's default values, so reading the scene file alone wouldn't do.)
	var main := (load("res://game/main.tscn") as PackedScene).instantiate()
	var mode: int = main.get("web_build")
	light = mode == 1 or (mode == 0 and OS.has_feature("web"))
	target_fps = main.get("target_fps")
	lowest_sharpness = main.get("lowest_sharpness")
	web_detail = main.get("web_detail")
	web_smooth_edges = main.get("web_smooth_edges")
	web_imposters = main.get("web_imposters")
	var start: float = main.get("web_start_sharpness")
	main.free()
	while _first < LADDER.size() - 1 and float(LADDER[_first].sharp) > start + 0.001:
		_first += 1


# --- What is wanted now --------------------------------------------------------------------

func automatic() -> bool:
	return _automatic and GameSettings.auto_quality


func sharpness() -> float:
	if GameSettings.sharpness > 0:
		return GameSettings.sharpness / 100.0
	return maxf(LADDER[step].sharp, lowest_sharpness)


func smooth_edges() -> Viewport.MSAA:
	match GameSettings.smooth_edges:
		GameSettings.Edges.ON:
			return Viewport.MSAA_4X
		GameSettings.Edges.OFF:
			return Viewport.MSAA_DISABLED
	if GameSettings.phone() or (light and not web_smooth_edges):
		return Viewport.MSAA_DISABLED
	return LADDER[step].edges


## How far the sun's shadows reach, in metres; 0 = no real shadows (BlobShadow stands in).
func sun_shadows() -> float:
	if light or compatibility:
		return 0.0
	return minf(LADDER[step].sun, 60.0 if GameSettings.phone() else 110.0)


func glow() -> bool:
	return bool(LADDER[step].glow) and not light and not GameSettings.phone()


## How far trees and plants are drawn, times the usual.
func reach() -> float:
	return LADDER[step].far


## The share of the clouds that is drawn.
func clouds() -> float:
	return LADDER[step].clouds


## Sets up a scene's sun and sky glow.
func apply_light(sun: DirectionalLight3D, env: Environment) -> void:
	var far := sun_shadows()
	sun.shadow_enabled = far > 0.0
	if far > 0.0:
		sun.directional_shadow_max_distance = far
	env.glow_enabled = glow()


## For the F3 readout.
func describe() -> String:
	return "step %d of %d%s, sharpness %d%%%s" % [step, LADDER.size() - 1, "" if automatic() else " (held)", roundi(sharpness() * 100.0), ", web settings" if light else ""]


## Call after a setting it depends on has changed.
func refresh() -> void:
	if not automatic() and step != _first:
		step = _first
	_apply()


func _apply() -> void:
	var root := get_tree().root
	root.scaling_3d_scale = sharpness()
	root.msaa_3d = smooth_edges()
	changed.emit()


# --- Watching the frame rate ---------------------------------------------------------------

## Call each frame that shows moving scenery (not while loading or paused). `can_climb` false
## only lets it step down: for the title screen, which is easier to draw than a ride.
func watch(can_climb := true) -> void:
	_watched = true
	_can_climb = can_climb


## Forget the frames so far: something else, such as loading, has just held them up.
func settle(seconds := SETTLE) -> void:
	_skip = seconds
	_frames.clear()
	_time = 0.0


func _process(_delta: float) -> void:
	# The real clock: Godot cuts delta short after a long frame.
	var now := Time.get_ticks_usec()
	var passed := (now - _last) / 1000000.0
	_last = now
	if not _watched or not automatic():
		settle()
		return
	_watched = false
	if passed > 1.0: # the browser tab was hidden, or the window dragged
		settle()
		return
	if _skip > 0.0:
		_skip -= passed
		return
	_frames.append(passed)
	_time += passed
	if _time < WINDOW or _frames.size() < 8:
		return
	# The usual frame, leaving out the longest few: one hiccup is not a slow device.
	_frames.sort()
	var keep := _frames.size() - maxi(1, floori(_frames.size() * 0.05))
	var sum := 0.0
	for i in keep:
		sum += _frames[i]
	fps = keep / sum
	var window := _time
	_frames.clear()
	_time = 0.0
	_decide(window)


func _decide(window: float) -> void:
	var want := target_fps
	var screen := DisplayServer.screen_get_refresh_rate()
	if screen > 20.0: # (a browser doesn't say)
		want = minf(want, screen)
	var share := fps / want
	if share >= ENOUGH:
		_no_use = 0.0
		_fall_step = -1
		_steady += window
		if _climbed and _steady > CLIMB_WAIT:
			_climbed = false
			_climb_wait = CLIMB_WAIT # it held
		if _can_climb and step > 0 and _steady >= _climb_wait:
			_climbed = true
			_go(step - 1)
		return
	_steady = 0.0
	if _climbed:
		_climbed = false
		_climb_wait = minf(_climb_wait * 2.0, CLIMB_WAIT_MOST)
		_go(step + 1)
		return
	if _no_use > 0.0 and fps > _no_use * 0.8:
		return
	if _fall_step < 0:
		_fall_step = step
		_fall_fps = fps
	if step < LADDER.size() - 1:
		_no_use = 0.0
		_go(step + (1 if share > 0.75 else (2 if share > 0.5 else 3)))
	elif _no_use <= 0.0 and fps > 20.0 and _fall_step < step and fps < _fall_fps * WORTH_IT:
		# All that, and no faster: a browser saving power, or a busy processor. Looks may stay.
		_no_use = fps
		_go(_fall_step)
		_fall_step = -1


func _go(to: int) -> void:
	step = clampi(to, 0, LADDER.size() - 1)
	print("[Quality] %.0f fps: now %s" % [fps, describe()])
	_steady = 0.0
	settle()
	_apply()
