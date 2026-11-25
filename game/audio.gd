class_name RideAudio
extends Node
## A soft wind rush that rises with speed, and slow procedural chimes (a pentatonic
## wind-chime) with reverb. Every sound is synthesised at start-up, so there are no audio
## files. Turn either off with `wind_enabled` / `chimes_enabled`, or M in game to mute.

@export var wind_enabled := true
@export var chimes_enabled := true
@export_range(-40.0, 6.0) var wind_db := -14.0
@export_range(-40.0, 6.0) var chimes_db := -17.0
## Gentle surf on the shore, heard as you come near the sea.
@export var surf_enabled := true
@export_range(-40.0, 6.0) var surf_db := -12.0

const RATE := 22050

var _wind: AudioStreamPlayer
var _surf: AudioStreamPlayer
var _voices: Array[AudioStreamPlayer] = []
var _bell: AudioStreamWAV
var _notes := PackedFloat32Array() ## Pitch scales of the scale's notes.
var _next_chime := 2.0
var _rng := RandomNumberGenerator.new()
var _bus := "Chimes"
var muted := false


func _ready() -> void:
	_rng.randomize()
	if AudioServer.get_bus_index(_bus) < 0:
		AudioServer.add_bus()
		var i := AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, _bus)
		var reverb := AudioEffectReverb.new()
		reverb.room_size = 0.85
		reverb.damping = 0.4
		reverb.wet = 0.45
		reverb.dry = 0.8
		AudioServer.add_bus_effect(i, reverb)
	if wind_enabled:
		_wind = AudioStreamPlayer.new()
		_wind.stream = _make_wind()
		_wind.volume_db = -60.0
		add_child(_wind)
		_wind.play()
	if surf_enabled:
		_surf = AudioStreamPlayer.new()
		_surf.stream = _make_surf()
		_surf.volume_db = -80.0
		add_child(_surf)
		_surf.play()
	if chimes_enabled:
		# C major pentatonic over two octaves, around C5.
		# One bell sample, played at different pitches.
		_bell = _make_chime(523.25)
		for semis in [0, 2, 4, 7, 9, 12, 14, 16, 19, 21]:
			_notes.append(pow(2.0, float(semis) / 12.0))
		for i in 6:
			var p := AudioStreamPlayer.new()
			p.bus = _bus
			p.volume_db = chimes_db
			add_child(p)
			_voices.append(p)


func set_muted(value: bool) -> void:
	muted = value
	AudioServer.set_bus_mute(0, muted)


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
	if _notes.is_empty():
		return
	_next_chime -= delta
	if _next_chime <= 0.0:
		_next_chime = _rng.randf_range(1.2, 4.5)
		var count := 1 if _rng.randf() < 0.6 else 2
		for i in count:
			var v := _free_voice()
			if v == null:
				return
			v.stream = _bell
			v.pitch_scale = _notes[_rng.randi() % _notes.size()]
			v.volume_db = chimes_db + _rng.randf_range(-6.0, 0.0)
			v.play()


func _free_voice() -> AudioStreamPlayer:
	for v in _voices:
		if not v.playing:
			return v
	return null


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


func _make_chime(freq: float) -> AudioStreamWAV:
	# A bell: a few inharmonic partials, each with its own decay, and a soft strike.
	var seconds := 4.0
	var n := int(RATE * seconds)
	var samples := PackedFloat32Array()
	samples.resize(n)
	var partials := [[1.0, 1.0, 1.1], [2.76, 0.45, 2.2], [5.4, 0.2, 3.5], [0.5, 0.25, 0.8]]
	for i in n:
		var t := float(i) / RATE
		var v := 0.0
		for p in partials:
			v += sin(TAU * freq * p[0] * t) * p[1] * exp(-t * p[2])
		v *= minf(t / 0.004, 1.0)
		samples[i] = v * 0.35
	return _to_wav(samples)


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
