extends Control
## The title screen: pick the seed, mountain, path and time of day, then ride. Options opens
## the settings card. Started with command-line options for testing (--autoplay, --tour...),
## it goes straight to the ride.

const MAIN := "res://game/main.tscn"

var _menu: PanelContainer
var _options: OptionsMenu
var _seed_box: SpinBox
var _world: TitleWorld
var _friends: FriendsCard
var _ride_button: Button
var _with: Label


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "--autoplay" or arg == "--demo" or arg.begins_with("--tour=") or arg.begins_with("--shots="):
			get_tree().change_scene_to_file.call_deferred(MAIN)
			return
	# Back at the title: on to the next seed, so it is always changing (lower it by one to
	# ride the same seed again). The first visit keeps the launch's date-and-time seed.
	if GameSettings.title_visits > 0:
		GameSettings.ride_seed += 1
	GameSettings.title_visits += 1
	Friends.phase = Friends.Phase.TITLE
	Friends.note = Callable()
	if not Friends.is_on():
		Friends.restore_choices()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = Ui.theme()
	# The rider rolling slowly along a ridge high above the bay, the camera circling.
	_world = TitleWorld.new()
	add_child(_world)

	_menu = Ui.card(self, 0.62)
	var v := _menu.get_child(0) as VBoxContainer
	v.add_child(Ui.title("Downhill Surf", 56))
	var sub := Ui.text("A slow, dreamy longboard ride down to the sea.", 20)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	var seed_row := HBoxContainer.new()
	seed_row.add_theme_constant_override("separation", 10)
	_seed_box = SpinBox.new()
	_seed_box.min_value = 0
	_seed_box.max_value = 99999999
	_seed_box.value = GameSettings.ride_seed
	_seed_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_seed_box.value_changed.connect(func(x: float) -> void: GameSettings.ride_seed = int(x))
	seed_row.add_child(_seed_box)
	seed_row.add_child(Ui.button("Random", func() -> void: _seed_box.value = randi() % 100000))
	v.add_child(Ui.row("Seed", seed_row, 150.0))
	v.add_child(Ui.row("Mountain", Ui.options(["Towering: big peak, high view", "Long: 3x higher, longer road", "Steep: 3x higher, same length", "Alpine: a massive snowy mountain"], GameSettings.mountain, func(i: int) -> void: GameSettings.mountain = i), 150.0))
	v.add_child(Ui.row("Bends", Ui.options(["Twisty: hairpins and curves", "Flowing: wider, gentler bends", "Long runs: long, fast stretches"], GameSettings.bends, func(i: int) -> void: GameSettings.bends = i), 150.0))
	v.add_child(Ui.row("Weather", Ui.options(["Clear: ice only high up", "Frosty: icy patches", "Icy: snow and lots of ice"], GameSettings.weather, func(i: int) -> void: GameSettings.weather = i), 150.0))
	v.add_child(Ui.row("Path", Ui.options(["Thin: a gravel path", "Medium: a narrow lane", "Wide: a two-lane road"], GameSettings.path_width, func(i: int) -> void:
		GameSettings.path_width = i
		_world.set_path(i)), 150.0))
	v.add_child(Ui.row("Time of day", Ui.options(GameSettings.TIME_NAMES, GameSettings.time_of_day, func(i: int) -> void:
		GameSettings.time_of_day = i
		_world.set_time(i)), 150.0))
	var ride := Ui.button("Ride", _ride, 60.0)
	_ride_button = ride
	v.add_child(ride)
	_with = Ui.text("", 18)
	_with.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_with)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	var opt := Ui.button("Options", _show_options, 46.0)
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(opt)
	var friends := Ui.button("Friends", _show_friends, 46.0)
	friends.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(friends)
	if not OS.has_feature("web"):
		var quit := Ui.button("Quit", func() -> void: get_tree().quit(), 46.0)
		quit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		buttons.add_child(quit)
	v.add_child(buttons)
	v.add_child(Ui.text("Lean A / D · Brake S or Space · W push off, or tuck when rolling · Hold Ctrl to drift\nRun out onto the grass to stop and look around · C camera · Esc menu", 15))
	_menu.custom_minimum_size = Vector2(600, 0)
	# On the left, leaving the right for the rider.
	_menu.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT, Control.PRESET_MODE_MINSIZE, 48)
	_menu.grow_horizontal = Control.GROW_DIRECTION_END

	_options = OptionsMenu.new()
	_options.visible = false
	add_child(_options)
	_options.closed.connect(func() -> void:
		_options.visible = false
		_menu.visible = true
		ride.grab_focus())
	_friends = FriendsCard.new()
	_friends.visible = false
	add_child(_friends)
	_friends.closed.connect(func() -> void:
		_friends.visible = false
		_menu.visible = true
		ride.grab_focus())
	Friends.changed.connect(_show_who)
	_show_who()
	ride.grab_focus.call_deferred()


## Who is riding along, under the Ride button. In a friend's ride, they pick it.
func _show_who() -> void:
	var names: Array[String] = []
	for number: int in Friends.room.dicOthers:
		names.append(Friends.friend_name(number))
	_ride_button.disabled = Friends.is_on() and not Friends.is_host()
	_with.visible = Friends.is_on()
	if _ride_button.disabled:
		var host := Friends.host_number()
		_with.text = "Waiting for %s to pick a ride" % (Friends.friend_name(host) if host != 0 else "your friend")
	else:
		_with.text = "Riding with " + ", ".join(names) if not names.is_empty() else "Your ride is open: nobody has joined yet"


## No input for a minute: start a ride that rides itself (the player can take over).
var _idle := 0.0


func _input(event: InputEvent) -> void:
	if GameSettings.is_player_input(event):
		_idle = 0.0


func _process(delta: float) -> void:
	if Friends.should_follow():
		Friends.follow()
		set_process(false)
		get_tree().change_scene_to_file(MAIN)
		return
	_idle = _idle + delta if not Friends.is_on() else 0.0
	if _idle >= GameSettings.IDLE_SECONDS:
		_idle = -INF
		GameSettings.demo = true
		_ride()


func _ride() -> void:
	GameSettings.save_settings()
	get_tree().change_scene_to_file(MAIN)


func _show_friends() -> void:
	_menu.visible = false
	_friends.open_card()


func _show_options() -> void:
	_menu.visible = false
	_options.visible = true


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		if _options.visible:
			_options.closed.emit()
		elif _friends.visible:
			_friends.closed.emit()
