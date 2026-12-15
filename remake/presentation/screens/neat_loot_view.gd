extends ScreenCanvas
## Uses the converted original Tekken 3 options background and bitmap fonts.
const Value = preload("res://core/ai/neat_value.gd")
const Loot = preload("res://app/neat_loot.gd")
var loot: Loot
var picture: Texture2D
var showing_menu := false
var opponent_page := false

func setup(hud_data: HudData, backdrop: Texture2D, model: Loot) -> void:
	setup_canvas(hud_data)
	picture = backdrop
	loot = model
	visible = not loot.pending.is_empty()

func toggle() -> void:
	if not loot.pending.is_empty():
		return
	showing_menu = not showing_menu
	opponent_page = false
	visible = showing_menu
	redraw()

func close_report() -> void:
	loot.acknowledge()
	visible = showing_menu
	redraw()

func handle(event: InputEvent) -> bool:
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo:
		if key.physical_keycode == KEY_U or key.keycode == KEY_U:
			toggle()
			return true
		if visible and not loot.pending.is_empty() and key.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
			close_report()
			return true
		if visible and loot.pending.is_empty() and key.keycode == KEY_P:
			loot.cycle_priority()
			redraw()
			return true
		if visible and loot.pending.is_empty() and key.keycode in [KEY_TAB, KEY_LEFT, KEY_RIGHT]:
			opponent_page = not opponent_page
			redraw()
			return true
	var click := event as InputEventMouseButton
	if visible and click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
		if not loot.pending.is_empty():
			if r(42, 408, 284, 40).has_point(click.position):
				close_report()
		else:
			opponent_page = not opponent_page
			redraw()
		return true
	return false

func _bar(y: float) -> void:
	var dark := Color(0.08, 0.08, 0.22)
	var bright := Color(0.45, 0.49, 0.76)
	gradient(24, y, 160, 25, dark, bright, dark, bright)
	gradient(184, y, 160, 25, bright, dark, bright, dark)
	line(24, y, 344, y, Color.WHITE)

func _pair(name: String, value: String, y: float) -> void:
	text(name, 0, 6, 27, y)
	text(value, 0, 7, 341 - text_width(value, 0), y)

func _draw() -> void:
	if loot == null or hud == null:
		return
	begin()
	black()
	image(picture, 0, 0, SCREEN.x, SCREEN.y)
	fill(15, 40, 338, 414, Color(0.02, 0.02, 0.08, 0.88))
	if not loot.pending.is_empty():
		_draw_report()
	else:
		_draw_equipment()

func _draw_equipment() -> void:
	_bar(51)
	centred("OPPONENT EQUIPMENT" if opponent_page else "NEAT EQUIPMENT", 1, 6, 184, 54)
	var items := loot.enemy if opponent_page else loot.gear
	var affinities := loot.enemy_affix if opponent_page else loot.gear_affix
	_pair("AVERAGE POWER", Loot.format_power(Loot.mean_power(items)), 87)
	for i in Loot.SLOTS.size():
		_pair(Loot.SLOTS[i] + " " + Loot.AFFINITIES[affinities[i]], Loot.format_power(items[i]), 114 + 19 * i)
	var stat := Loot.stats(items, affinities)
	var names: Array[String] = ["HEALTH", "ATTACK", "DEFENCE", "REGEN", "CRITICAL"]
	for i in names.size():
		_pair(names[i], Loot.format_power(stat[i]), 278 + 19 * i)
	_pair("EXPERIENCE", "0" if loot.experience < 0.0 else Loot.format_power(loot.experience), 380)
	centred("AUTO EQUIP / DISCARD ON", 0, 6, 184, 400)
	centred("P PRIORITY: " + ("POWER" if loot.priority < 0 else Loot.AFFINITIES[loot.priority]), 0, 6, 184, 415)
	centred("U CLOSE   TAB SWITCH", 0, 7, 184, 433)
	if loot.save_error:
		centred("LOOT SAVE ERROR", 0, 7, 184, 446)

func _draw_report() -> void:
	var d := loot.pending
	_bar(51)
	centred("OFFLINE RESULTS", 1, 6, 184, 54)
	centred("TIME AWAY", 0, 6, 184, 92)
	centred(Loot.elapsed_text(Value.integer(d.get("seconds", 0), 0)), 0, 7, 184, 117)
	_pair("EST. WINS", str(Value.integer(d.get("wins", 0), 0)), 152)
	var xp := Value.number(d.get("xp", -1.0), -1.0)
	_pair("EXPERIENCE", "0" if xp < 0.0 else Loot.format_power(xp), 176)
	_pair("DROPS", str(Value.integer(d.get("drops", 0), 0)), 200)
	_pair("AUTO EQUIPPED", str(Value.integer(d.get("upgrades", 0), 0)), 224)
	_pair("DISCARDED", str(Value.integer(d.get("discarded", 0), 0)), 248)
	_pair("POWER BEFORE", Loot.format_power(Value.number(d.get("before", 0.0), 0.0)), 272)
	_pair("POWER AFTER", Loot.format_power(Value.number(d.get("after", 0.0), 0.0)), 296)
	var slot := Value.integer(d.get("slot", -1), -1)
	if slot >= 0 and slot < Loot.SLOTS.size():
		centred("BEST DROP", 0, 6, 184, 330)
		centred(Loot.SLOTS[slot] + " " + Loot.format_power(Value.number(d.get("best", 0.0), 0.0)), 0, 7, 184, 353)
	else:
		centred("NO EQUIPMENT FOUND", 0, 6, 184, 340)
	_bar(408)
	centred("CONTINUE", 1, 6, 184, 411)
	centred("PRESS ENTER", 0, 7, 184, 438)
