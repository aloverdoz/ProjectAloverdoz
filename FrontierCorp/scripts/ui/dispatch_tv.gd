extends Control

const DURATION := 11.0
static var messages: Array = []
var next_in := 90.0
var remaining := 0.0
var cursor := -1
var hud
var line: Label
var timer: ProgressBar

class Relay extends Control:
	func _draw() -> void:
		var center := size * .5
		var teal := Color("#6fe3ce")
		draw_circle(center, 28, Color("#14343d"))
		draw_arc(center, 28, 0, TAU, 48, Color("#37777c"), 1.5, true)
		draw_circle(center, 3.5, teal)
		for a in [0.0, PI]:
			for r in [10.0, 17.0]:
				draw_arc(center, r, a-.82, a+.82, 16, teal, 2.2, true)

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	hide()
	var panel := PanelContainer.new()
	add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color("#101d27f5")
	bg.border_color = Color("#61dbc4")
	bg.border_width_left = 3
	bg.set_corner_radius_all(7)
	bg.set_content_margin_all(12)
	panel.add_theme_stylebox_override("panel",bg)
	var row := UI.hbox(12)
	panel.add_child(row)
	var icon := Relay.new()
	icon.custom_minimum_size = Vector2(58,58)
	row.add_child(icon)
	var column := UI.vbox(5)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(column)
	column.add_child(UI.label("ЦЕНТР УПРАВЛЕНИЯ",13,Color("#72e6cd")))
	line = UI.label("",16,Color("#edf5fb"))
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(line)
	timer = ProgressBar.new()
	timer.show_percentage = false
	timer.custom_minimum_size.y = 2
	for key in ["fill","background"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color("#54c6b5" if key=="fill" else "#28444b")
		timer.add_theme_stylebox_override(key,style)
	column.add_child(timer)
	for child in find_children("*","Control",true,false):
		child.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var dismiss:=UI.button("×",func():
		remaining=0.0
		next_in=randf_range(245,385)
		hide())
	dismiss.size_flags_vertical=Control.SIZE_SHRINK_BEGIN
	row.add_child(dismiss)

func transmit() -> void:
	if messages.is_empty():
		messages = JSON.parse_string(FileAccess.get_file_as_string("res://catalog/broadcasts.json"))
	if messages.is_empty(): return
	# Old saves reference the previous catalogue of 5000 messages.
	cursor = (randi() if cursor < 0 else cursor) % messages.size()
	line.text = str(messages[cursor])
	cursor = (cursor+1)%messages.size()
	remaining = hud.game.island.rule("tv_seconds") if hud.game.island!=null else DURATION
	remaining *= 2.5
	timer.max_value = remaining
	timer.value = remaining
	show()

func _process(delta: float) -> void:
	if hud == null or hud.game == null: return
	if not Prefs.get_value("quips_on", true) or hud.game.flags.get("quiet",false):
		if visible: hide()
		remaining = 0
		next_in = 90
		return
	if hud.any_window_open() or not hud.root.visible or hud.game.photo_mode:
		hide()
		return
	if remaining <= 0:
		next_in -= delta
		if next_in > 0: return
		transmit()
	var bounds: Vector2 = get_parent().size
	size = Vector2(minf(520,bounds.x-28),0)
	position = Vector2(bounds.x-size.x-14,maxf(4,bounds.y-size.y-142))
	remaining = maxf(0,remaining-delta)
	timer.value = remaining
	visible = remaining > 0
	if not visible: next_in = randf_range(245,385)
