class_name RideMusic
extends Node
## Slow, seeded, zen music: soft piano, a warm pad and wind chimes, on the Music bus.
##
## The seed picks the key, the mode, the tempo and the chord progression, so every run has
## its own tune (and the same seed always the same one). It follows the ride: sparse and
## hushed in tunnels (muffled too), a little fuller with speed, chimes when the view opens
## up, and at the village it settles home on the key's own chord.
##
## Every sound is synthesised at start-up from a few sampled-in-code notes, so there are no
## audio files.

const RATE := 22050
const MODES := {
	"major pentatonic": [0, 2, 4, 7, 9],
	"minor pentatonic": [0, 3, 5, 7, 10],
	"lydian": [0, 2, 4, 6, 7, 9, 11],
	"dorian": [0, 2, 3, 5, 7, 9, 10],
	"mixolydian": [0, 2, 4, 5, 7, 9, 10],
	"major": [0, 2, 4, 5, 7, 9, 11],
	"aeolian": [0, 2, 3, 5, 7, 8, 10],
}
const PROGRESSIONS := [[0, 3, 4, 0], [0, 5, 3, 4], [0, 4, 5, 3], [0, 2, 3, 0], [0, 3, 0, 4], [5, 3, 0, 4], [0, 1, 3, 0], [3, 4, 0, 0]]
const NOTE_NAMES := ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]

@export_range(-40.0, 6.0) var piano_db := -9.0
@export_range(-40.0, 6.0) var chime_db := -17.0
@export_range(-40.0, 6.0) var pad_db := -21.0

## 0..1: how fast the ride is going.
var speed := 0.0
## 0..1: how open the view is (the town and the sea in sight).
var openness := 0.0
var in_tunnel := false
var description := ""

static var _piano: AudioStreamWAV
static var _chime: AudioStreamWAV
static var _pad: AudioStreamWAV

var _rng := RandomNumberGenerator.new()
var _root := 60 # MIDI note of the key's tonic (around middle C)
var _scale: Array = []
var _prog: Array = []
var _bpm := 60.0
var _eighth := 0.5
var _clock := 0.0
var _tick := -1
var _melody := 0 # scale step of the last melody note
var _resting := 0
var _resolve := false
var _resolved := false
var _voices: Array[AudioStreamPlayer] = []
var _pads: Array[AudioStreamPlayer] = []
var _next_pad := 0
var _later: Array = [] # [time, midi, kind, db]
var _hush := 0.0
var _started := false
var _lowpass: AudioEffectLowPassFilter


func _ready() -> void:
	if _piano == null:
		_piano = _make_piano()
		_chime = _make_chime()
		_pad = _make_pad()
	for i in 14:
		var p := AudioStreamPlayer.new()
		p.bus = "Music"
		add_child(p)
		_voices.append(p)
	for i in 6:
		var p := AudioStreamPlayer.new()
		p.bus = "Music"
		p.stream = _pad
		p.volume_db = -80.0
		add_child(p)
		_pads.append(p)
	var bus := AudioServer.get_bus_index("Music")
	if bus >= 0 and AudioServer.get_bus_effect_count(bus) > 0 and AudioServer.get_bus_effect(bus, 0) is AudioEffectLowPassFilter:
		_lowpass = AudioServer.get_bus_effect(bus, 0)


## Compose this run's tune from the seed and start from the top.
func start(p_seed: int) -> void:
	_rng.seed = hash(p_seed * 6151 + 29)
	var modes := MODES.keys()
	var mode: String = modes[_rng.randi() % modes.size()]
	_scale = MODES[mode]
	_root = 55 + _rng.randi_range(0, 9)
	_bpm = _rng.randf_range(50.0, 66.0)
	_eighth = 60.0 / _bpm / 2.0
	_prog = PROGRESSIONS[_rng.randi() % PROGRESSIONS.size()].duplicate()
	if _rng.randf() < 0.4:
		_prog.reverse()
		if _prog[0] != 0:
			_prog[_prog.size() - 1] = 0 # end the loop at home
	_clock = 0.0
	_tick = -1
	_melody = _rng.randi_range(0, _scale.size() - 1)
	_resting = 0
	_resolve = false
	_resolved = false
	_hush = 0.0
	_later.clear()
	for p in _pads:
		p.stop()
	description = "%s %s, %d bpm" % [NOTE_NAMES[_root % 12], mode, int(_bpm)]
	_started = true


func stop() -> void:
	_started = false
	for p in _pads:
		_fade(p, -80.0, 2.0)


## Head for home: the next chord is the key's own, with a last slow arpeggio.
func resolve() -> void:
	_resolve = true


func _process(delta: float) -> void:
	if _lowpass != null:
		var want := 650.0 if in_tunnel else 20000.0
		_lowpass.cutoff_hz = exp(lerpf(log(_lowpass.cutoff_hz), log(want), 1.0 - exp(-delta * 2.5)))
	_hush = lerpf(_hush, 1.0 if in_tunnel else 0.0, 1.0 - exp(-delta * 1.5))
	if not _started:
		return
	_clock += delta
	for i in range(_later.size() - 1, -1, -1):
		var e: Array = _later[i]
		if _clock >= float(e[0]):
			_play(e[1], e[2], e[3])
			_later.remove_at(i)
	var tick := int(_clock / _eighth)
	while _tick < tick:
		_tick += 1
		_on_eighth(_tick)


func _on_eighth(t: int) -> void:
	var bar_eighths := 8
	var chord_len := bar_eighths * 2
	var in_chord := t % chord_len
	var ci := floori(float(t) / chord_len) % _prog.size()
	if in_chord == 0:
		if _resolve and not _resolved:
			_resolved = true
			_prog = [0]
			ci = 0
			_arpeggio()
		_chord_pad(_prog[ci])
	var deg: int = _prog[0 if _resolved else ci]
	var energy := clampf(0.25 + 0.45 * speed + 0.3 * openness, 0.0, 1.0) * (1.0 - 0.7 * _hush)
	if _resolved:
		energy *= 0.45
	# Left hand: the chord's root low on the downbeat, sometimes a fifth on the way.
	if in_chord == 0:
		_play(_note(deg, -1), "piano", piano_db - 3.0)
	elif in_chord == 6 and _rng.randf() < 0.5 * energy:
		_play(_note(deg + 2, -1), "piano", piano_db - 7.0)
	elif in_chord == 8 and _rng.randf() < 0.6:
		_play(_note(deg + 4, -1), "piano", piano_db - 6.0)
	# Melody: unhurried phrases with long rests.
	if _resting > 0:
		_resting -= 1
	else:
		var strong := t % 2 == 0
		var p := (0.1 + 0.32 * energy) * (1.3 if strong else 0.6)
		if _rng.randf() < p:
			var walk: int = [-2, -1, -1, 0, 1, 1, 2][_rng.randi() % 7]
			_melody = clampi(_melody + walk, -2, _scale.size() * 2)
			# Lean towards the chord's own notes on the downbeats.
			if in_chord % 4 == 0 and _rng.randf() < 0.5:
				var tones := [deg, deg + 2, deg + 4]
				_melody = _nearest(tones, _melody)
			_play(_note(_melody, 0), "piano", piano_db + _rng.randf_range(-5.0, 0.0))
			if _rng.randf() < 0.08:
				_resting = _rng.randi_range(6, 14) # breathe
	# Wind chimes, more of them as the view opens up.
	if _rng.randf() < (0.02 + 0.12 * openness + 0.03 * speed) * (1.0 - 0.8 * _hush):
		var n := 1 if _rng.randf() < 0.6 else _rng.randi_range(2, 4)
		var base := _rng.randi_range(0, _scale.size() - 1)
		for k in n:
			var when := _clock + float(k) * _rng.randf_range(0.12, 0.35)
			_later.append([when, _note(base + k * (1 + _rng.randi() % 2), 2), "chime", chime_db + _rng.randf_range(-6.0, 0.0)])


## A slow rising arpeggio of the home chord, for arriving.
func _arpeggio() -> void:
	var steps := [0, 2, 4, 7, 9]
	for k in steps.size():
		_later.append([_clock + float(k) * _eighth * 1.5, _note(steps[k], 0), "piano", piano_db - 1.0 - float(k)])
	_later.append([_clock + 5.0 * _eighth * 1.5, _note(0, 2), "chime", chime_db + 2.0])


func _nearest(tones: Array, at: int) -> int:
	var best := at
	var bd := 999
	var n := _scale.size()
	for t: int in tones:
		for o in [-n, 0, n]:
			var c: int = t + o
			if absi(c - at) < bd:
				bd = absi(c - at)
				best = c
	return best


## MIDI note of a scale step (any integer, wrapping into octaves) in octave `oct` from the root.
func _note(deg: int, oct: int) -> int:
	var n := _scale.size()
	var o := floori(float(deg) / float(n))
	var i := deg - o * n
	return _root + 12 * (o + oct) + int(_scale[i])


func _chord_pad(deg: int) -> void:
	# Fade the old chord out, the new one in: root, fifth (scale step +4) and the third.
	for p in _pads:
		if p.playing:
			_fade(p, -80.0, 3.0)
	for st: int in [deg, deg + 4, deg + 2]:
		var p := _pads[_next_pad]
		_next_pad = (_next_pad + 1) % _pads.size()
		p.pitch_scale = pow(2.0, float(_note(st, -1) - 48) / 12.0)
		p.volume_db = -60.0
		p.play(_rng.randf_range(0.0, 3.0))
		_fade(p, pad_db - (0.0 if st == deg else 3.0) - 6.0 * _hush, 2.5)


func _fade(p: AudioStreamPlayer, db: float, seconds: float) -> void:
	var tw := create_tween()
	tw.tween_property(p, "volume_db", db, seconds)
	if db <= -79.0:
		tw.tween_callback(p.stop)


func _play(midi: int, kind: String, db: float) -> void:
	var v: AudioStreamPlayer = null
	for p in _voices:
		if not p.playing:
			v = p
			break
	if v == null:
		v = _voices[_rng.randi() % _voices.size()]
	match kind:
		"chime":
			v.stream = _chime
			v.pitch_scale = pow(2.0, float(midi - 84) / 12.0)
		_:
			v.stream = _piano
			v.pitch_scale = pow(2.0, float(midi - 60) / 12.0)
	v.volume_db = db - 8.0 * _hush
	v.play()


# --- Instruments (synthesised once) ---------------------------------------------------------

static func _make_piano() -> AudioStreamWAV:
	# A soft felt piano at middle C: a few slightly stretched partials, each fading at its
	# own pace, with a gentle hammer.
	var f := 261.63
	var n := int(RATE * 5.0)
	var s := PackedFloat32Array()
	s.resize(n)
	var parts := []
	for k in range(1, 8):
		var fk := f * k * sqrt(1.0 + 0.0004 * k * k)
		parts.append([TAU * fk / RATE, 1.0 / pow(k, 1.5) * (0.6 if k == 2 else 1.0), (0.9 + 0.75 * k) / RATE])
	for i in n:
		var v := 0.0
		for p: Array in parts:
			v += sin(float(p[0]) * i) * float(p[1]) * exp(-float(p[2]) * i)
		var t := float(i) / RATE
		v *= minf(t / 0.006, 1.0) * (0.6 + 0.4 * exp(-t * 3.0))
		s[i] = v * 0.42
	return _to_wav(s)


static func _make_chime() -> AudioStreamWAV:
	# A small bell (C6): inharmonic partials, long shimmering decay.
	var f := 1046.5
	var n := int(RATE * 5.0)
	var s := PackedFloat32Array()
	s.resize(n)
	var parts := [[1.0, 1.0, 0.7], [2.76, 0.4, 1.6], [5.4, 0.18, 2.8], [8.93, 0.08, 4.0], [0.5, 0.15, 0.9]]
	for i in n:
		var t := float(i) / RATE
		var v := 0.0
		for p: Array in parts:
			v += sin(TAU * f * float(p[0]) * t) * float(p[1]) * exp(-t * float(p[2]))
		s[i] = v * minf(t / 0.003, 1.0) * 0.32
	return _to_wav(s)


static func _make_pad() -> AudioStreamWAV:
	# A warm, slowly breathing tone at C3, looping seamlessly (every partial fits a whole
	# number of cycles into the loop).
	var seconds := 4.0
	var n := int(RATE * seconds)
	var base := roundf(130.81 * seconds) / seconds
	var s := PackedFloat32Array()
	s.resize(n)
	var parts := [[1.0, 1.0], [2.0, 0.35], [3.0, 0.12], [4.0, 0.05]]
	for i in n:
		var t := float(i) / RATE
		var v := 0.0
		for p: Array in parts:
			var fr := base * float(p[0])
			v += sin(TAU * fr * t) * float(p[1])
			v += sin(TAU * (fr + 1.0 / seconds) * t + 1.3) * float(p[1]) * 0.7 # a slow chorus
		v *= 0.85 + 0.15 * sin(TAU * t / seconds)
		s[i] = v * 0.22
	var wav := _to_wav(s)
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = n
	return wav


static func _to_wav(samples: PackedFloat32Array) -> AudioStreamWAV:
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
