class_name FriendsCard
extends PanelContainer
## The Friends card on the title screen: your name, the server, and opening a ride of your own or
## joining a friend's with their share code.

signal closed

var _name_box: LineEdit
var _address_box: LineEdit
var _code_box: LineEdit
var _out: VBoxContainer # not in a ride
var _in: VBoxContainer # in one
var _code: Label
var _who: Label
var _trouble: Label
var _buttons: Array[Button] = []


func _ready() -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.16, 0.3, 0.86)
	sb.set_corner_radius_all(18)
	sb.set_content_margin_all(26)
	add_theme_stylebox_override("panel", sb)
	set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	custom_minimum_size = Vector2(620, 0)
	var v := _column(self, 14)
	v.add_child(Ui.title("Ride with friends", 36))

	_out = _column(v, 14)
	_name_box = _edit("What friends see", NoisyServer.INT_MOST_NAME)
	_out.add_child(Ui.row("Your name", _name_box, 150.0))
	_address_box = _edit("such as games.example.com", 200)
	_out.add_child(Ui.row("Server", _address_box, 150.0))
	_button(_out, "Open a ride of your own", func() -> void: _go(""))
	var join := HBoxContainer.new()
	join.add_theme_constant_override("separation", 12)
	_code_box = _edit("Their code", NoisyServer.INT_CODE)
	_code_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_code_box.text_submitted.connect(func(_t: String) -> void: _join())
	join.add_child(_code_box)
	_button(join, "Join a friend", _join)
	_out.add_child(join)

	_in = _column(v, 14)
	_code = Ui.title("", 64)
	_in.add_child(_code)
	_who = _words(_in)
	_button(_in, "Leave the ride", func() -> void: Friends.leave())

	_trouble = _words(v)
	_button(v, "Back", func() -> void: closed.emit())
	Friends.changed.connect(_look)


static func _column(parent: Node, gap: int) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", gap)
	parent.add_child(v)
	return v


func _button(parent: Node, text: String, on_press: Callable) -> void:
	var b := Ui.button(text, on_press, 46.0)
	parent.add_child(b)
	_buttons.append(b)


static func _edit(hint: String, most: int) -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = hint
	e.max_length = most
	return e


static func _words(parent: Node) -> Label:
	var l := Ui.text("", 18)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(l)
	return l


func open_card() -> void:
	_name_box.text = Friends.server.strName
	_address_box.text = Friends.address()
	_trouble.text = ""
	visible = true
	_look()


func _join() -> void:
	var code := NoisyServer.clean_code(_code_box.text)
	if code.is_empty():
		_trouble.text = "A code has %d letters and digits." % NoisyServer.INT_CODE
		_trouble.visible = true
		return
	_go(code)


func _go(code: String) -> void:
	Friends.set_player(_name_box.text, _address_box.text)
	_trouble.text = "Connecting..."
	_trouble.visible = true
	for b in _buttons:
		b.disabled = true
	var wrong := (await Friends.open()) if code.is_empty() else (await Friends.join(code))
	for b in _buttons:
		b.disabled = false
	_trouble.text = wrong
	_look()


func _look() -> void:
	if not visible:
		return
	var on := Friends.is_on()
	_out.visible = not on
	_in.visible = on
	if on:
		_code.visible = Friends.is_host()
		_code.text = Friends.server.strCode
		var names: Array[String] = []
		for number: int in Friends.room.dicOthers:
			var said: Dictionary = Friends.about.get(number, {})
			names.append(Friends.friend_name(number) + (" (has another version of the game)" if said.is_empty() else ""))
		if Friends.is_host():
			_who.text = "Friends join with this code. Then go back and pick a ride."
			if not names.is_empty():
				_who.text += "\nHere now: " + ", ".join(names)
		else:
			_who.text = "You ride along with: " + ", ".join(names) if not names.is_empty() else "Looking for your friend..."
	if on or not Friends.room.strTrouble.is_empty():
		_trouble.text = Friends.room.strTrouble
	_trouble.visible = not _trouble.text.is_empty()
