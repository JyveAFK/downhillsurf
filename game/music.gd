class_name RideMusic
extends Node
## Slow, seeded, calm music on the Music bus: mostly soft sustained chords, with now and
## then a short phrase that walks along the scale and comes to rest on a note of the chord,
## and a single soft bell when the bay first opens up.
##
## The seed picks the key, the mode (calm ones only), the tempo and the chord progression,
## so every run has its own tune (and the same seed always the same one). Phrases come in
## pairs, question and answer: the answer repeats the question's shape and comes home. It
## follows the ride: hushed in tunnels (muffled too), a few more phrases with speed and with
## the view, and at the village it settles home on the key's own chord.
##
## The seed also picks the style: the lead instrument (felt piano, electric piano, soft
## marimba, breathy flute or music box), how often the chords change, how often phrases come
## and how high they sit. Options > Instrument can fix one instrument for every seed
## (GameSettings.music_instrument; -1 is "By seed"). Every sound is synthesised in code, so
## there are no audio files.

const RATE := 22050
const MODES := {
	"major pentatonic": [0, 2, 4, 7, 9],
	"minor pentatonic": [0, 3, 5, 7, 10],
	"dorian": [0, 2, 3, 5, 7, 9, 10],
	"major": [0, 2, 4, 5, 7, 9, 11],
	"aeolian": [0, 2, 3, 5, 7, 8, 10],
}
const PROGRESSIONS := [[0, 3, 4, 0], [0, 5, 3, 4], [0, 4, 5, 3], [0, 3, 0, 4], [5, 3, 0, 4], [3, 4, 0, 0], [0, 5, 3, 0]]
const NOTE_NAMES := ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]
## Rhythms for a phrase, in eighths between its notes (the last note rings on).
const RHYTHMS := [[2, 2, 4], [2, 2, 2, 4], [4, 2, 2, 4], [3, 1, 4], [2, 2, 2, 2, 4], [4, 4, 4]]

@export_range(-40.0, 6.0) var lead_db := -15.0
@export_range(-40.0, 6.0) var bass_db := -20.0
@export_range(-40.0, 6.0) var bell_db := -22.0
@export_range(-40.0, 6.0) var pad_db := -20.0
## How often a phrase starts (0..1 chance at each chord change, before speed and view).
@export_range(0.0, 1.0) var phrase_chance := 0.3

## 0..1: how fast the ride is going.
var speed := 0.0
## 0..1: how open the view is (the town and the sea in sight).
var openness := 0.0
var in_tunnel := false
var description := ""
## Lead instrument; -1 follows GameSettings.music_instrument (and that, if -1, the seed).
var instrument := -1

static var _leads := {}
static var _chime: AudioStreamWAV
static var _pad: AudioStreamWAV

var _rng := RandomNumberGenerator.new()
var _root := 60 # MIDI note of the key's tonic (around middle C)
var _scale: Array = []
var _prog: Array = []
var _bpm := 56.0
var _eighth := 0.5
var _clock := 0.0
var _tick := -1
var _resolve := false
var _resolved := false
var _voices: Array[AudioStreamPlayer] = []
var _pads: Array[AudioStreamPlayer] = []
var _next_pad := 0
var _pad_centre := 52.0
var _later: Array = [] # [time, midi, kind, db]
var _hush := 0.0
var _started := false
var _lowpass: AudioEffectLowPassFilter
var _rest := 0 # chord changes to wait before the next phrase
var _question: Array = [] # [steps, rhythm] of the last phrase, for its answer
var _bell_armed := true
var _bell_wait := 0.0
# The seed's style.
var _seed_kind := 0 # its instrument
var _chord_len := 16 # eighths per chord
var _phrase_mul := 1.0 # how often phrases come
var _lead_oct := -1 # octave the phrases sit in


func _ready() -> void:
	if _chime == null:
		_chime = _make_chime()
		_pad = _make_pad()
	for i in 10:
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


## The lead instrument's sample (at middle C), made the first time it is wanted.
static func lead_sample(kind: int) -> AudioStreamWAV:
	if not _leads.has(kind):
		match kind:
			1: _leads[kind] = _make_epiano()
			2: _leads[kind] = _make_marimba()
			3: _leads[kind] = _make_flute()
			4: _leads[kind] = _make_music_box()
			_: _leads[kind] = _make_piano()
	return _leads[kind]


## Compose this run's tune from the seed and start from the top.
func start(p_seed: int) -> void:
	_rng.seed = hash(p_seed * 6151 + 29)
	var modes := MODES.keys()
	var mode: String = modes[_rng.randi() % modes.size()]
	_scale = MODES[mode]
	_root = 55 + _rng.randi_range(0, 9)
	_bpm = _rng.randf_range(50.0, 62.0)
	_eighth = 60.0 / _bpm / 2.0
	_prog = PROGRESSIONS[_rng.randi() % PROGRESSIONS.size()].duplicate()
	# The style from its own generator, so adding it left each seed's key and chords as they were.
	var style := RandomNumberGenerator.new()
	style.seed = hash(p_seed * 313 + 7)
	_seed_kind = style.randi() % GameSettings.INSTRUMENT_NAMES.size()
	_chord_len = 24 if style.randf() < 0.35 else 16
	_phrase_mul = style.randf_range(0.6, 1.45)
	_lead_oct = 0 if style.randf() < 0.3 else -1
	_clock = 0.0
	_tick = -1
	_resolve = false
	_resolved = false
	_hush = 0.0
	_rest = 1
	_question = []
	_bell_armed = true
	_bell_wait = 0.0
	_later.clear()
	for p in _pads:
		p.stop()
	lead_sample(_lead_kind()) # make it now, not on the first note
	description = "%s %s, %d bpm, %s, %s chords, %s phrases%s" % [NOTE_NAMES[_root % 12], mode, int(_bpm), GameSettings.INSTRUMENT_NAMES[_lead_kind()].to_lower(),
			"slow" if _chord_len > 16 else "steady", "sparse" if _phrase_mul < 0.9 else ("chatty" if _phrase_mul > 1.2 else "some"), ", high" if _lead_oct == 0 else ""]
	_started = true


func stop() -> void:
	_started = false
	for p in _pads:
		_fade(p, -80.0, 2.0)


## Head for home: the next chord is the key's own, with a last slow arpeggio.
func resolve() -> void:
	_resolve = true


func _lead_kind() -> int:
	if instrument >= 0:
		return instrument
	return GameSettings.music_instrument if GameSettings.music_instrument >= 0 else _seed_kind


func _process(delta: float) -> void:
	if _lowpass != null:
		var want := 650.0 if in_tunnel else 20000.0
		_lowpass.cutoff_hz = exp(lerpf(log(_lowpass.cutoff_hz), log(want), 1.0 - exp(-delta * 2.5)))
	_hush = lerpf(_hush, 1.0 if in_tunnel else 0.0, 1.0 - exp(-delta * 1.5))
	if not _started:
		return
	_clock += delta
	# One soft bell when the bay first opens up; again only if the view has closed and
	# opened again, and a few minutes on.
	_bell_wait -= delta
	if openness < 0.3:
		_bell_armed = true
	if _bell_armed and openness > 0.6 and _hush < 0.2 and _bell_wait <= 0.0:
		_bell_armed = false
		_bell_wait = 180.0
		_play(_note(0, 1), "bell", bell_db)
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
	var chord_len := _chord_len # two (or three) bars of 4/4 in eighths
	if t % chord_len != 0:
		return
	var ci := floori(float(t) / chord_len) % _prog.size()
	if _resolve and not _resolved:
		_resolved = true
		_prog = [0]
		ci = 0
		_arpeggio()
	var deg: int = _prog[ci]
	_chord_pad(deg)
	# The chord's root, low and soft, once at the start of each chord.
	_play(_note(deg, -1), "lead", bass_db - 6.0 * _hush)
	if _resolved:
		return
	# Now and then a phrase: question, then (usually) its answer at the next chance.
	if _rest > 0:
		_rest -= 1
		return
	var energy := clampf(0.25 + 0.4 * speed + 0.35 * openness, 0.0, 1.0) * (1.0 - 0.8 * _hush)
	if _rng.randf() > phrase_chance * _phrase_mul * (0.6 + energy) and _question.is_empty():
		return
	_phrase(deg)


## A short phrase over chord `deg`: a few notes stepping along the scale, landing on one of
## the chord's own notes. An answer repeats the question's shape and comes to rest lower.
func _phrase(deg: int) -> void:
	var steps: Array = []
	var rhythm: Array = []
	var answer := not _question.is_empty()
	if answer:
		steps = _question[0]
		rhythm = _question[1]
		_question = []
		_rest = _rng.randi_range(1, 3) # then a breath of a few bars
	else:
		rhythm = RHYTHMS[_rng.randi() % RHYTHMS.size()]
		var dir := 1 if _rng.randf() < 0.5 else -1
		for i in rhythm.size() - 1:
			steps.append(dir * (2 if _rng.randf() < 0.15 else 1))
			if _rng.randf() < 0.2:
				dir = -dir
		_question = [steps, rhythm] if _rng.randf() < 0.75 else []
		if _question.is_empty():
			_rest = _rng.randi_range(1, 3)
	# Work back from where it should land, so the last note is a chord tone.
	var n := _scale.size()
	var land := _nearest([deg, deg + 2, deg + 4] if not answer else [deg, deg + 2], n + (1 if answer else 2))
	var notes := [land]
	for i in range(steps.size() - 1, -1, -1):
		notes.push_front(int(notes[0]) - int(steps[i]))
	var at := _clock + _eighth * 2.0 # start on the next beat
	for i in notes.size():
		var soft := -2.5 * float(i == notes.size() - 1) + _rng.randf_range(-2.5, 0.0)
		_later.append([at, _note(notes[i], _lead_oct), "lead", lead_db + soft - 2.0 * float(_lead_oct + 1)])
		if i < rhythm.size():
			at += _eighth * float(rhythm[i])


## A slow rising arpeggio of the home chord, for arriving, and the bell.
func _arpeggio() -> void:
	var steps := [0, 2, 4]
	var n := _scale.size()
	for k in steps.size():
		_later.append([_clock + _eighth * 2.0 * float(k + 1), _note(_nearest([steps[k]], n + steps[k]), -1), "lead", lead_db - 1.0 - float(k)])
	_later.append([_clock + _eighth * 10.0, _note(0, 1), "bell", bell_db])


func _nearest(tones: Array, at: int) -> int:
	var best := at
	var bd := 999
	var n := _scale.size()
	for t: int in tones:
		for o in [-2 * n, -n, 0, n, 2 * n]:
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
	# Fade the old chord out, the new one in, each note moved to the octave nearest the last
	# chord's (smooth voice leading): root, third and fifth.
	for p in _pads:
		if p.playing:
			_fade(p, -80.0, 4.0)
	var notes: Array = []
	for st: int in [deg, deg + 2, deg + 4]:
		var m := _note(st, -1)
		while float(m) < _pad_centre - 6.0:
			m += 12
		while float(m) > _pad_centre + 6.0:
			m -= 12
		notes.append(m)
	var c := 0.0
	for m: int in notes:
		c += float(m)
	_pad_centre = lerpf(_pad_centre, clampf(c / 3.0, 48.0, 60.0), 0.5)
	for k in notes.size():
		var p := _pads[_next_pad]
		_next_pad = (_next_pad + 1) % _pads.size()
		p.pitch_scale = pow(2.0, float(int(notes[k]) - 48) / 12.0)
		p.volume_db = -60.0
		p.play(_rng.randf_range(0.0, 3.0))
		_fade(p, pad_db - (0.0 if k == 0 else 2.5) - 8.0 * _hush, 3.5)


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
		"bell":
			v.stream = _chime
			v.pitch_scale = pow(2.0, float(midi - 84) / 12.0)
		_:
			v.stream = lead_sample(_lead_kind())
			v.pitch_scale = pow(2.0, float(midi - 60) / 12.0)
	v.volume_db = db - 8.0 * _hush
	v.play()


# --- Instruments (synthesised once) ---------------------------------------------------------

## Partials at middle C: each [ratio, level, decay per second]; with an attack time.
static func _additive(parts: Array, seconds: float, attack: float, level: float) -> PackedFloat32Array:
	var f := 261.63
	var n := int(RATE * seconds)
	var s := PackedFloat32Array()
	s.resize(n)
	for i in n:
		var t := float(i) / RATE
		var v := 0.0
		for p: Array in parts:
			v += sin(TAU * f * float(p[0]) * t) * float(p[1]) * exp(-t * float(p[2]))
		s[i] = v * minf(t / attack, 1.0) * level
	# Fade the tail so it never clicks off.
	var tail := int(RATE * 0.3)
	for i in tail:
		s[n - tail + i] *= 1.0 - float(i) / float(tail)
	return s


static func _make_piano() -> AudioStreamWAV:
	# A soft felt piano: mostly the fundamental, a gentle second and third, all rounded off
	# (the felt dulls the hammer), fading slowly.
	return _to_wav(_additive([[1.0, 1.0, 0.9], [2.001, 0.28, 1.6], [3.003, 0.08, 2.6], [4.006, 0.03, 3.6]], 4.5, 0.012, 0.42))


static func _make_epiano() -> AudioStreamWAV:
	# A warm electric piano: a sine with a soft bell-like tine on the attack (FM), a slow
	# tremolo, a long mellow decay.
	var f := 261.63
	var n := int(RATE * 4.5)
	var s := PackedFloat32Array()
	s.resize(n)
	for i in n:
		var t := float(i) / RATE
		var idx := 1.2 * exp(-t * 5.0) + 0.15
		var v := sin(TAU * f * t + idx * sin(TAU * f * t)) * exp(-t * 0.8)
		v += sin(TAU * f * 14.0 * t) * 0.03 * exp(-t * 30.0) # tine
		v *= 1.0 + 0.08 * sin(TAU * 4.5 * t)
		s[i] = v * minf(t / 0.004, 1.0) * 0.36
	var tail := int(RATE * 0.3)
	for i in tail:
		s[n - tail + i] *= 1.0 - float(i) / float(tail)
	return _to_wav(s)


static func _make_marimba() -> AudioStreamWAV:
	# A soft marimba (soft mallets): a round fundamental and its tuned bar partials (4x and
	# 10x), short and woody.
	return _to_wav(_additive([[1.0, 1.0, 2.2], [3.93, 0.16, 9.0], [9.8, 0.03, 18.0]], 2.4, 0.004, 0.5))


static func _make_flute() -> AudioStreamWAV:
	# A breathy flute: a gentle swell, a pure tone with a little second and third, a touch of
	# breath noise and a slow, late vibrato, then a soft fade.
	var f := 261.63
	var n := int(RATE * 2.6)
	var s := PackedFloat32Array()
	s.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var breath := 0.0
	var phase := 0.0
	for i in n:
		var t := float(i) / RATE
		var vib := 1.0 + 0.006 * sin(TAU * 5.0 * t) * smoothstep(0.3, 0.9, t)
		phase += TAU * f * vib / RATE
		var v := sin(phase) + 0.18 * sin(2.0 * phase) + 0.06 * sin(3.0 * phase)
		breath += (rng.randf_range(-1.0, 1.0) - breath) * 0.3
		var env := smoothstep(0.0, 0.12, t) * (1.0 - smoothstep(1.2, 2.6, t))
		s[i] = (v + breath * 0.12) * env * 0.36
	return _to_wav(s)


static func _make_music_box() -> AudioStreamWAV:
	# A soft music box: a pure comb tone an octave up with a faint high overtone, ringing.
	return _to_wav(_additive([[2.0, 1.0, 1.1], [5.98, 0.12, 3.5], [1.0, 0.18, 1.6]], 3.5, 0.002, 0.3))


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
