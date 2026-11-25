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
var _surf: AudioStreamPlayer
var muted := false


func _ready() -> void:
	if wind_enabled:
		_wind = AudioStreamPlayer.new()
		_wind.bus = "Wind"
		_wind.stream = _make_wind()
		_wind.volume_db = -60.0
		add_child(_wind)
		_wind.play()
	if surf_enabled:
		_surf = AudioStreamPlayer.new()
		_surf.bus = "Surf"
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


## Call every frame with the rider's speed (m/s).
func update(delta: float, speed: float, in_tunnel: bool) -> void:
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
