class_name RideAudio
extends Node
## A soft wind rush that rises with speed (Wind bus) and gentle surf near the sea (Surf
## bus). The music is RideMusic. Every sound is synthesised at start-up, so there are no
## audio files. M in game mutes everything.

@export var wind_enabled := true
@export_range(-40.0, 6.0) var wind_db := -14.0
## Gentle surf on the shore, heard as you come near the sea.
@export var surf_enabled := true
@export_range(-40.0, 6.0) var surf_db := -12.0

const RATE := 22050

var _wind: AudioStreamPlayer
## Wheels on grass and gravel: a rough crunch, louder and quicker the faster you roll.
@export_range(-40.0, 6.0) var crunch_db := -10.0
var _crunch: AudioStreamPlayer
## A sliding board (drifting): a soft hiss of wheels skating, brighter on ice.
@export_range(-40.0, 6.0) var hiss_db := -14.0
var _hiss: AudioStreamPlayer
var _surf: AudioStreamPlayer
var muted := false
## Gull calls by the sea.
@export var gulls_enabled := true
@export_range(-40.0, 6.0) var gull_db := -16.0
var _gull: AudioStreamWAV
var _gull_player: AudioStreamPlayer
var _next_gull := 12.0
var _near_sea := 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	if wind_enabled:
		_wind = AudioStreamPlayer.new()
		_wind.bus = "Wind"
		_wind.stream = _make_wind()
		_wind.volume_db = -60.0
		add_child(_wind)
		_wind.play()
	_crunch = AudioStreamPlayer.new()
	_crunch.bus = "Wind"
	_crunch.stream = _make_crunch()
	_crunch.volume_db = -80.0
	add_child(_crunch)
	_crunch.play()
	_hiss = AudioStreamPlayer.new()
	_hiss.bus = "Wind"
	_hiss.stream = _make_hiss()
	_hiss.volume_db = -80.0
	add_child(_hiss)
	_hiss.play()
	if surf_enabled:
		_surf = AudioStreamPlayer.new()
		_surf.bus = "Surf"
	if gulls_enabled:
		_rng.randomize()
		_gull = _make_gull()
		_gull_player = AudioStreamPlayer.new()
		_gull_player.bus = "Surf"
		_gull_player.stream = _gull
		add_child(_gull_player)
		_surf.stream = _make_surf()
		_surf.volume_db = -80.0
		add_child(_surf)
		_surf.play()


func set_muted(value: bool) -> void:
	muted = value
	AudioServer.set_bus_mute(0, muted or GameSettings.volume["Master"] <= 0.001)


## How near the sea is, 0 (far) .. 1 (on the seafront). Call every frame.
func update_surf(delta: float, near: float) -> void:
	if _surf:
		var target := surf_db - 50.0 * (1.0 - clampf(near, 0.0, 1.0))
		_surf.volume_db = lerpf(_surf.volume_db, target, 1.0 - exp(-delta * 1.5))
	# Now and then a gull calls, only down by the sea.
	_near_sea = near
	if _gull != null and near > 0.4:
		_next_gull -= delta
		if _next_gull <= 0.0:
			_next_gull = _rng.randf_range(18.0, 45.0)
			gull_call(near)


## A gull call or two (also when a flock of gulls flies over), louder nearer the sea.
func gull_call(near := -1.0) -> void:
	if _gull == null:
		return
	if near < 0.0:
		near = _near_sea
	var p := _gull_player
	p.pitch_scale = _rng.randf_range(0.88, 1.12)
	p.volume_db = gull_db - 14.0 * (1.0 - clampf(near, 0.0, 1.0)) + _rng.randf_range(-4.0, 0.0)
	p.play()


## Call every frame with the rider's speed (m/s), and `rough` (0 on the road, 1 well out on
## the grass).
func update(delta: float, speed: float, in_tunnel: bool, rough := 0.0, slide := 0.0, icy := 0.0) -> void:
	if _hiss:
		var amount := clampf(slide, 0.0, 1.0) * clampf(speed / 8.0, 0.0, 1.0)
		var target := hiss_db - 50.0 * (1.0 - sqrt(amount)) if amount > 0.01 else -80.0
		_hiss.volume_db = lerpf(_hiss.volume_db, target, 1.0 - exp(-delta * 8.0))
		_hiss.pitch_scale = lerpf(0.85, 1.3, clampf(icy, 0.0, 1.0)) * lerpf(0.9, 1.1, clampf(speed / 25.0, 0.0, 1.0))
	if _crunch:
		var amount := clampf(rough, 0.0, 1.0) * clampf(speed / 6.0, 0.0, 1.0)
		var target := crunch_db - 60.0 * (1.0 - sqrt(amount)) if amount > 0.01 else -80.0
		_crunch.volume_db = lerpf(_crunch.volume_db, target, 1.0 - exp(-delta * 10.0))
		_crunch.pitch_scale = lerpf(0.8, 1.25, clampf(speed / 15.0, 0.0, 1.0))
	if _wind:
		var t := clampf(speed / 18.0, 0.0, 1.0)
		var target := wind_db - 22.0 * (1.0 - t) + (3.0 if in_tunnel else 0.0)
		_wind.volume_db = lerpf(_wind.volume_db, target, 1.0 - exp(-delta * 2.0))
		_wind.pitch_scale = lerpf(0.75, 1.35, t)


func _make_wind() -> AudioStreamWAV:
	# Brown-ish noise through a slowly wandering low-pass, looped seamlessly by crossfading.
	var seconds := 6.0
	var n := int(RATE * seconds)
	var fade := int(RATE * 0.75)
	var samples := PackedFloat32Array()
	samples.resize(n + fade)
	var lp := 0.0
	var lp2 := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	for i in n + fade:
		var gust := 0.5 + 0.5 * sin(float(i) / RATE * 0.9) * sin(float(i) / RATE * 0.37 + 1.0)
		var cut := 0.01 + 0.03 * gust
		lp += (rng.randf_range(-1.0, 1.0) - lp) * cut
		lp2 += (lp - lp2) * 0.2
		samples[i] = lp2 * (0.6 + 0.4 * gust) * 6.0
	for i in fade:
		var t := float(i) / float(fade)
		samples[i] = samples[i] * t + samples[n + i] * (1.0 - t)
	samples.resize(n)
	var wav := _to_wav(samples)
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = n
	return wav


func _make_surf() -> AudioStreamWAV:
	# Waves: soft noise that swells as each wave breaks and hisses back out, about every
	# 7 seconds, three waves to the loop (crossfaded so it loops seamlessly).
	var seconds := 21.0
	var n := int(RATE * seconds)
	var fade := int(RATE * 1.5)
	var samples := PackedFloat32Array()
	samples.resize(n + fade)
	var lp := 0.0
	var lp2 := 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var periods := [6.4, 7.6, 7.0]
	for i in n + fade:
		var t := fmod(float(i) / RATE, seconds)
		var k := 0
		var start := 0.0
		while k < 2 and t > start + float(periods[k]):
			start += float(periods[k])
			k += 1
		var ph: float = (t - start) / periods[k]
		# Rise to the break, then a long fizzing fall.
		var env := smoothstep(0.0, 0.18, ph) * exp(-maxf(ph - 0.18, 0.0) * 3.2)
		var bright := 0.04 + 0.18 * env
		lp += (rng.randf_range(-1.0, 1.0) - lp) * bright
		lp2 += (lp - lp2) * 0.35
		samples[i] = lp2 * (0.12 + 0.88 * env) * 3.2
	for i in fade:
		var u := float(i) / float(fade)
		samples[i] = samples[i] * u + samples[n + i] * (1.0 - u)
	samples.resize(n)
	var wav := _to_wav(samples)
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = n
	return wav


func _make_crunch() -> AudioStreamWAV:
	# Grit under the wheels: a bed of low, rough noise with crackles (tiny stones and dry
	# stalks snapping) scattered through it, and a slow bumpy swell.
	var n := int(RATE * 3.0)
	var s := PackedFloat32Array()
	s.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var lp := 0.0
	var crack := 0.0
	var crack_lp := 0.0
	for i in n:
		var t := float(i) / RATE
		lp += (rng.randf_range(-1.0, 1.0) - lp) * 0.08
		if rng.randf() < 0.004:
			crack = rng.randf_range(0.4, 1.0) * (1.0 if rng.randf() < 0.5 else -1.0)
		crack *= 0.93
		var c := crack * rng.randf_range(-1.0, 1.0)
		crack_lp += (c - crack_lp) * 0.45
		var bump := 0.75 + 0.25 * sin(t * TAU * 2.3) * sin(t * TAU * 0.9 + 1.0)
		s[i] = (lp * 1.4 + crack_lp * 0.9) * bump * 0.5
	# Fade the loop's ends into each other.
	var fade := int(RATE * 0.2)
	for i in fade:
		var k := float(i) / float(fade)
		s[i] = s[i] * k + s[n - fade + i] * (1.0 - k)
	s.resize(n - fade)
	var wav := _to_wav(s)
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = n - fade
	return wav


func _make_hiss() -> AudioStreamWAV:
	# A skating hiss: bright noise (high-passed) with a slow scrape-like flutter.
	var n := int(RATE * 2.0)
	var s := PackedFloat32Array()
	s.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 23
	var lp := 0.0
	var lp2 := 0.0
	for i in n:
		var t := float(i) / RATE
		var w := rng.randf_range(-1.0, 1.0)
		lp += (w - lp) * 0.35
		lp2 += (lp - lp2) * 0.06
		var flutter := 0.7 + 0.3 * sin(t * TAU * 7.0) * sin(t * TAU * 1.3 + 0.5)
		s[i] = (lp - lp2) * flutter * 0.6
	var fade := int(RATE * 0.2)
	for i in fade:
		var k := float(i) / float(fade)
		s[i] = s[i] * k + s[n - fade + i] * (1.0 - k)
	s.resize(n - fade)
	var wav := _to_wav(s)
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = n - fade
	return wav


func _make_gull() -> AudioStreamWAV:
	# Two or three "kyow" cries: a bright, reedy tone that leaps up then falls away, with a
	# little rasp, the last one longer.
	var cries := [[0.0, 0.32], [0.42, 0.3], [0.86, 0.5]]
	var n := int(RATE * 1.5)
	var s := PackedFloat32Array()
	s.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		var v := 0.0
		for c: Array in cries:
			var u := (t - float(c[0])) / float(c[1])
			if u < 0.0 or u > 1.0:
				continue
			var f := lerpf(1350.0, 2350.0, smoothstep(0.0, 0.18, u)) - 1050.0 * smoothstep(0.18, 1.0, u)
			f *= 1.0 + 0.012 * sin(t * TAU * 28.0)
			phase += TAU * f / RATE
			var env := smoothstep(0.0, 0.06, u) * (1.0 - smoothstep(0.6, 1.0, u))
			var tone := sin(phase) * 0.6 + sin(phase * 2.0) * 0.3 + sin(phase * 3.0) * 0.18 + sin(phase * 4.0) * 0.08
			v += (tone + rng.randf_range(-0.25, 0.25)) * env
		s[i] = v * 0.32
	return _to_wav(s)


func _to_wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = data
	return wav
