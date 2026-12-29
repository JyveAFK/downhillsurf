extends Node
## Checks riding with friends by riding: opens or joins a ride on a real NoisyServer, goes down
## by itself, and prints how far off the guesses about the friends were. Start one for each
## friend, each with its own user folder (XDG_DATA_HOME on Linux):
##
##   godot --headless res://tools/friends_check.tscn -- --autoplay --server=localhost:5090 --name=Ann --code-file=/tmp/code --host=1 --seed=5
##   godot --headless res://tools/friends_check.tscn -- --autoplay --server=localhost:5090 --name=Bob --code-file=/tmp/code
##
## --host=N opens the ride and starts when N friends are there. --late=S joins S seconds later.
## --code=C joins without the file.
## --busy leans, tucks, drifts and brakes at random. --seconds=N ends it after so long. --next=S
## (host): the next seed after S seconds. --skip=F starts at this share of the way down.
## --pause=S pauses for three seconds after S seconds.

var _args := {}
var _missed := []
var _seen := {}
var _time := 0.0
var _tell := 0.0
var _rng := RandomNumberGenerator.new()
var _act := 0.0
var _went_on := false
var _skipped := false


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		_args[arg.trim_prefix("--").get_slice("=", 0)] = arg.get_slice("=", 1)
	get_tree().current_scene = null
	reparent.call_deferred(get_tree().root)
	process_priority = 100
	Friends.set_player(_args.get("name", "Rider"), _args.get("server", "localhost:5090"))
	_rng.randomize()
	if _args.has("late"):
		await get_tree().create_timer(float(_args.late)).timeout
	var file: String = _args.get("code-file", "/tmp/code")
	if _args.has("host"):
		_say_wrong(await Friends.open())
		FileAccess.open(file, FileAccess.WRITE).store_string(Friends.server.strCode)
		while Friends.group().size() < int(_args.host):
			await get_tree().process_frame
		get_tree().change_scene_to_file("res://game/main.tscn")
	else:
		while not _args.has("code") and (not FileAccess.file_exists(file) or FileAccess.get_file_as_string(file).length() != 5):
			await get_tree().create_timer(0.2).timeout
		_say_wrong(await Friends.join(_args.get("code", "") if _args.has("code") else FileAccess.get_file_as_string(file)))
		while not Friends.should_follow():
			await get_tree().process_frame
		Friends.follow()
		get_tree().change_scene_to_file("res://game/main.tscn")


func _say_wrong(wrong: String) -> void:
	if not wrong.is_empty():
		print("[friends_check] FAIL: ", wrong)
		get_tree().quit(1)


func _process(delta: float) -> void:
	var main := get_tree().current_scene
	if main == null or not "_friends" in main or main._friends == null:
		return
	if Friends.phase != Friends.Phase.RIDING:
		return
	_time += delta
	if _args.has("skip") and not _skipped:
		_skipped = true
		main._rider.s = float(_args.skip) * main.course.length
	if _args.has("pause"):
		if _time > float(_args.pause) and main.state == main.State.RIDING:
			main._pause()
		elif _time > float(_args.pause) + 3.0:
			_args.erase("pause")
			main._resume()
	if _args.has("busy") and main.state == main.State.RIDING:
		main._autoplay = false
		if main._rider.mode == Rider.Mode.OFF and main._rider.off_time > 2.0:
			Input.action_press("push")
		_act -= delta
		if _act < 0.0:
			_act = _rng.randf_range(0.5, 3.0)
			for a: String in ["brake", "lean_left", "lean_right", "push", "drift"]:
				Input.action_release(a)
			if main._rider.speed < 4.0 or _rng.randf() < 0.3:
				Input.action_press("push")
			elif _rng.randf() < 0.15:
				Input.action_press("drift")
			var q := _rng.randf()
			if q < 0.5:
				Input.action_press("lean_left" if q < 0.25 else "lean_right", _rng.randf_range(0.3, 0.8))
			elif q < 0.65:
				Input.action_press("brake", _rng.randf_range(0.4, 1.0))
	for number: int in main._friends.riders:
		var r: FriendRider = main._friends.riders[number]
		if r.is_known() and _seen.get(number, 0.0) != r._heard_at:
			_seen[number] = r._heard_at
			_missed.append(r.missed.length())
	_tell -= delta
	if _tell <= 0.0:
		_tell = 5.0
		var line := "[friends_check] %s t=%.1f clock=%d s=%.1f %s" % [_args.get("name", ""), _time, Time.get_unix_time_from_system() * 1000.0, main._rider.s, "coast" if main._rider.coasting else ""]
		for number: int in main._friends.riders:
			var r: FriendRider = main._friends.riders[number]
			line += " | %s s=%.1f %s shift=%.0f road differs by %.4f m" % [r.friend_name, r.whole_s(), "seen" if r.visible else "hidden", r.town_shift.length(), (Friends.about[number].end as Vector3).distance_to(Friends.road_end)]
		print(line)
	if _args.has("next") and not _went_on and _time > float(_args.next):
		_went_on = true
		_time = 0.0
		main._on_ride_requested(main.run_seed + 1)
	if _args.has("seconds") and _time > float(_args.seconds):
		_missed.sort()
		var n := _missed.size()
		if n > 0:
			print("[friends_check] %s: %d notes, off by %.2f m half the time, under %.2f m 95%% of the time, %.2f m at most" % [_args.get("name", ""), n, _missed[n >> 1], _missed[int(n * 0.95)], _missed[-1]])
		get_tree().quit()
