extends Node
## Plays this run's music with one instrument, for listening tests. Record it with the movie
## writer, which saves the sound as a .wav beside the frames:
##   godot --path . --write-movie /tmp/clip/f.png --fixed-fps 10 --quit-after 400 \
##     --resolution 64x64 res://tools/music_clip.tscn -- --instrument=0 --seed=7   (leave out --instrument for the seed's own)
## The view "opens up" halfway (the bell), and at the end the tune comes home.

var _music: RideMusic
var _t := 0.0


func _ready() -> void:
	var run_seed := 7
	var inst := -1 # -1: the seed picks
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="):
			run_seed = int(arg.get_slice("=", 1))
		elif arg.begins_with("--instrument="):
			inst = int(arg.get_slice("=", 1))
	_music = RideMusic.new()
	if "instrument" in _music:
		_music.instrument = inst
	add_child(_music)
	_music.speed = 0.5
	_music.start(run_seed)
	print("[Music] ", _music.description)


func _process(delta: float) -> void:
	_t += delta
	_music.openness = 1.0 if _t > 15.0 else 0.1
	if _t > 32.0 and _t - delta <= 32.0:
		_music.resolve()
