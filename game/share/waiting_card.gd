class_name WaitingCard
extends Control
## What shows at the top of the mountain while friends wait for each other: a row for everyone,
## with a ring while their road is being built and a full dot once they are there. When all are,
## the host sees an arrow to push off, and then all see the seconds count down. No words, as in
## the rest of the ride.

const ROW := 34.0

var _countdown: Label
var _rows: Array = [] # [name, colour, ready]
var _arrow := false
var _time := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_countdown = Ui.title("", 150)
	_countdown.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_countdown.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_countdown.grow_vertical = Control.GROW_DIRECTION_BOTH
	_countdown.position.y -= 140.0
	add_child(_countdown)
	visible = false


func stop() -> void:
	visible = false


## Every frame while waiting. `seconds`: until the start, or INF.
func show_group(seconds: float) -> void:
	visible = true
	_time += get_process_delta_time()
	_rows.clear()
	var me := Friends.server.strName
	_rows.append([me if not me.is_empty() else "Rider %d" % Friends.room.intNumber, Friends.colour(Friends.room.intNumber), true])
	var group := Friends.group()
	for number: int in group:
		_rows.append([Friends.friend_name(number), Friends.colour(number), group[number]])
	_arrow = is_inf(seconds) and Friends.is_host()
	_countdown.text = str(ceili(seconds)) if seconds < Friends.COUNTDOWN + 1.0 and seconds > 0.0 else ""
	queue_redraw()


func _draw() -> void:
	var font := get_theme_default_font()
	var wide := 0.0
	for r: Array in _rows:
		wide = maxf(wide, font.get_string_size(r[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x)
	wide += 74.0
	var box := Rect2(Vector2(size.x - wide - 24.0, 24.0), Vector2(wide, ROW * _rows.size() + 24.0))
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0.08, 0.16, 0.3, 0.72)
	back.set_corner_radius_all(18)
	draw_style_box(back, box)
	for i in _rows.size():
		var middle := box.position + Vector2(30.0, 12.0 + ROW * (float(i) + 0.5))
		var colour: Color = (_rows[i][1] as Color).lightened(0.25)
		if _rows[i][2]:
			draw_circle(middle, 9.0, colour)
		else: # a ring going round
			draw_arc(middle, 8.0, _time * 4.0, _time * 4.0 + TAU * 0.7, 24, colour, 3.0, true)
		draw_string(font, middle + Vector2(20.0, 8.0), _rows[i][0], HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color.WHITE)
	if _arrow:
		var ready_now := Friends.all_ready()
		var beat := 0.5 + 0.5 * sin(_time * 4.0) if ready_now else 0.0
		var px := 72.0 + 12.0 * beat
		var at := Vector2(size.x * 0.5, size.y * 0.3)
		Glyph.draw_icon(self, Glyph.Kind.UP, Rect2(at - Vector2(px, px) * 0.5, Vector2(px, px)), Color(1, 1, 1, 0.9 if ready_now else 0.3), 3.0)
