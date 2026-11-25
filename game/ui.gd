class_name Ui
extends RefCounted
## Shared look for the menus: rounded blue cards, big titles, plain labels.


static func theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 22
	return t


static func card(parent: Control, alpha := 0.72) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.16, 0.3, alpha)
	sb.set_corner_radius_all(18)
	sb.set_content_margin_all(28)
	p.add_theme_stylebox_override("panel", sb)
	p.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	p.grow_horizontal = Control.GROW_DIRECTION_BOTH
	p.grow_vertical = Control.GROW_DIRECTION_BOTH
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	p.add_child(v)
	if parent != null:
		parent.add_child(p)
	return p


static func title(t: String, size := 44) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.35))
	return l


static func text(t: String, size := 22) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	return l


static func button(t: String, on_press: Callable, height := 0.0) -> Button:
	var b := Button.new()
	b.text = t
	if height > 0.0:
		b.custom_minimum_size = Vector2(0, height)
	b.pressed.connect(on_press)
	return b


## A row: a fixed-width label, then the control.
static func row(label: String, control: Control, label_width := 190.0) -> HBoxContainer:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", 12)
	var l := text(label)
	l.custom_minimum_size = Vector2(label_width, 0)
	r.add_child(l)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.add_child(control)
	return r


static func options(names: Array, selected: int, on_select: Callable) -> OptionButton:
	var o := OptionButton.new()
	for n: String in names:
		o.add_item(n)
	o.selected = selected
	o.item_selected.connect(on_select)
	return o
