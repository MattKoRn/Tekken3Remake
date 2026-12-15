extends ScreenCanvas
## NEAT overlay with bounded, resolution-scaled text and independent layout regions.
const Value = preload("res://core/ai/neat_value.gd")
const Loot = preload("res://app/neat_loot.gd")
var loot: Loot
var picture: Texture2D
var showing_menu := false
var opponent_page := false
var detail_page := false
var selected_slot := 0
var notice: Label
var combat_panel: ColorRect
var combat_labels: Array[Label] = []
var notice_serial := 0
var notice_start := 0
const NOTICE_MS := 3200
const PANEL := Color(0.045, 0.060, 0.095, 0.98)
const CARD := Color(0.085, 0.110, 0.155)
const ROW := Color(0.105, 0.135, 0.180)
const INK := Color(0.92, 0.95, 1.0)
const MUTED := Color(0.65, 0.72, 0.81)
const ACCENT := Color(0.36, 0.77, 1.0)
const GOLD := Color(1.0, 0.79, 0.39)
const REPORT_BUTTON := Rect2(24, 418, 320, 34)
const SLOT_ROWS := Rect2(24, 104, 320, 152)
const CRAFT_BUTTON := Rect2(24, 407, 156, 27)
const SWITCH_BUTTON := Rect2(188, 407, 156, 27)
const RARITY_COLORS: Array[Color] = [Color.WHITE, Color.GREEN, Color.DODGER_BLUE, Color.MEDIUM_PURPLE, Color.ORANGE, Color.HOT_PINK, Color.GOLD]

func setup(hud_data: HudData, backdrop: Texture2D, model: Loot) -> void:
	setup_canvas(hud_data)
	picture = backdrop
	loot = model
	# Sibling overlay, not the pausing equipment view.
	notice = Label.new()
	notice.name = "LootRewardNotice"
	notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	notice.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	notice.add_theme_font_size_override("font_size", 18)
	notice.add_theme_color_override("font_outline_color", Color.BLACK)
	notice.add_theme_constant_override("outline_size", 6)
	get_parent().add_child(notice)
	notice.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	notice.offset_left = -240.0
	notice.offset_right = 240.0
	notice.offset_top = 12.0
	notice.offset_bottom = 52.0
	notice.z_index = 20
	notice.hide()
	combat_panel = ColorRect.new()
	combat_panel.name = "NEATCombatNumbers"
	combat_panel.color = Color(0.025, 0.045, 0.075, 0.82)
	combat_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	combat_panel.z_index = 19
	get_parent().add_child(combat_panel)
	for side in 2:
		var item := Label.new()
		item.mouse_filter = Control.MOUSE_FILTER_IGNORE
		item.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		item.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		item.clip_text = true
		item.add_theme_color_override("font_color", ACCENT if side == 0 else GOLD)
		combat_panel.add_child(item)
		combat_labels.append(item)
	combat_panel.hide()
	notice_serial = loot.notification_serial
	visible = not loot.pending.is_empty()
	if visible:
		Log.info("NEAT offline rewards: " + str(loot.pending))

func _process(_delta: float) -> void:
	if loot == null or not is_instance_valid(notice):
		return
	var now := Time.get_ticks_msec()
	if notice_serial != loot.notification_serial:
		notice_serial = loot.notification_serial
		notice_start = now
		notice.text = loot.notification_text
		notice.add_theme_color_override("font_color", RARITY_COLORS[clampi(loot.notification_tier, 0, RARITY_COLORS.size() - 1)])
	var elapsed := now - notice_start
	if notice_start == 0 or elapsed >= NOTICE_MS or visible:
		if notice.visible:
			notice.hide()
		return
	var fade := clampf(minf(float(elapsed) / 220.0, float(NOTICE_MS - elapsed) / 450.0), 0.0, 1.0)
	var pulse := 0.92 + 0.08 * sin(float(elapsed) * 0.012) if loot.notification_tier >= 4 else 1.0
	notice.modulate = Color(pulse, pulse, pulse, fade)
	notice.offset_top = 12.0 - 16.0 * (1.0 - fade)
	notice.offset_bottom = notice.offset_top + 40.0
	notice.show()

## Actual fixed-point HP converted to the game's ordinary damage units.
static func hp_text(amount: int) -> String:
	return "%.1f" % (float(amount) / 65536.0)

func update_combat(f: FightState, active: bool, frame: Rect2) -> void:
	if not is_instance_valid(combat_panel):
		return
	if not active or visible or not frame.has_area() or f == null or f.loot_attack.size() != 2 or f.fighters.size() < 2:
		combat_panel.hide()
		return
	var font_size := clampi(roundi(frame.size.y * 0.021), 10, 20)
	var panel_height := float(font_size * 5 + 8)
	var panel_width := minf(frame.size.x * 0.90, 950.0)
	combat_panel.position = Vector2(frame.position.x + (frame.size.x - panel_width) * 0.5, frame.end.y - panel_height - 8.0)
	combat_panel.size = Vector2(panel_width, panel_height)
	for i in 2:
		var fighter := f.fighters[i]
		var hit := "Last hit: --"
		if f.loot_hit_count[i] > 0:
			hit = ("CRITICAL  -" if f.loot_last_critical[i] != 0 else "Last hit: -") + hp_text(f.loot_last_hit[i])
		var item := combat_labels[i]
		item.text = "%s  HP %s / %s\n%s\nTaken %s  |  Healed +%s\nCritical hits dealt: %d" % ["NEAT" if i == 0 else "COM", hp_text(fighter.health), hp_text(fighter.health_max), hit, hp_text(f.loot_damage_total[i]), hp_text(f.loot_heal_total[i]), f.loot_critical_hits[i]]
		item.position = Vector2(float(i) * panel_width * 0.5 + 4.0, 0.0)
		item.size = Vector2(maxf(1.0, panel_width * 0.5 - 8.0), panel_height)
		var fit := font_size
		var font: Font = ThemeDB.fallback_font
		for line_text: String in item.text.split("\n"):
			while fit > 1 and font.get_string_size(line_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fit).x > item.size.x:
				fit -= 1
		item.add_theme_font_size_override("font_size", fit)
	combat_panel.show()

func toggle() -> void:
	if not loot.pending.is_empty():
		return
	showing_menu = not showing_menu
	opponent_page = false
	detail_page = false
	visible = showing_menu
	redraw()

func close_report() -> void:
	loot.acknowledge()
	visible = showing_menu or not loot.pending.is_empty()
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
		if visible and loot.pending.is_empty() and key.keycode == KEY_H:
			detail_page = not detail_page
			redraw()
			return true
		if visible and loot.pending.is_empty() and key.keycode in [KEY_UP, KEY_DOWN]:
			selected_slot = posmod(selected_slot + (1 if key.keycode == KEY_DOWN else -1), Loot.SLOTS.size())
			redraw()
			return true
		if visible and loot.pending.is_empty() and key.keycode == KEY_C:
			if not opponent_page and not detail_page:
				loot.craft(selected_slot)
			redraw()
			return true
		if visible and loot.pending.is_empty() and key.keycode in [KEY_TAB, KEY_LEFT, KEY_RIGHT]:
			opponent_page = not opponent_page
			detail_page = false
			redraw()
			return true
	var click := event as InputEventMouseButton
	if visible and click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
		if not loot.pending.is_empty():
			if _hit(REPORT_BUTTON, click.position):
				close_report()
		else:
			if _hit(SLOT_ROWS, click.position) and not detail_page:
				for i in Loot.SLOTS.size():
					if _hit(Rect2(24, 104 + 19 * i, 320, 19), click.position):
						selected_slot = i
			elif _hit(CRAFT_BUTTON, click.position) and not opponent_page and not detail_page:
				loot.craft(selected_slot)
			elif _hit(SWITCH_BUTTON, click.position) and not detail_page:
				opponent_page = not opponent_page
				detail_page = false
			redraw()
		return true
	return false

# Shared design grid in the original 368 x 480 logical screen. Measure every
# string against its own cell before drawing so even huge counters cannot overlap.
func _hit(area: Rect2, position_value: Vector2) -> bool:
	box = layout_box()
	return r(area.position.x, area.position.y, area.size.x, area.size.y).has_point(position_value)

func _label(value: String, x: float, y: float, w: float, h: float, nominal: int = 12, colour: Color = INK, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var area := r(x, y, w, h)
	if area.size.x < 1.0 or area.size.y < 1.0:
		return
	var font: Font = ThemeDB.fallback_font
	var scale_value := minf(box.size.x / float(SCREEN.x), box.size.y / float(SCREEN.y))
	var font_size := maxi(1, roundi(float(nominal) * scale_value))
	while font_size > 1 and (font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > area.size.x or font.get_height(font_size) > area.size.y):
		font_size -= 1
	var baseline := area.position.y + (area.size.y - font.get_height(font_size)) * 0.5 + font.get_ascent(font_size)
	target.draw_string(font, Vector2(area.position.x, baseline), value, align, area.size.x, font_size, colour)

func _header(kicker: String, heading: String, subtitle: String) -> void:
	_label(kicker, 24, 20, 320, 13, 10, ACCENT)
	_label(heading, 24, 34, 320, 27, 22)
	_label(subtitle, 24, 62, 320, 17, 11, MUTED)
	fill(24, 83, 320, 1, ACCENT)

func _section(heading: String, y: float) -> void:
	_label(heading, 24, y, 320, 15, 10, ACCENT)

func _metric(name: String, value: String, x: float, y: float, w: float, colour: Color = INK) -> void:
	fill(x, y, w, 36, CARD)
	_label(name, x + 7, y + 2, w - 14, 13, 10, MUTED)
	_label(value, x + 7, y + 15, w - 14, 19, 15, colour)

func _pair(name: String, value: String, y: float, x: float = 24.0, w: float = 320.0) -> void:
	_label(name, x + 6, y, w * 0.44 - 6, 17, 11, MUTED)
	_label(value, x + w * 0.46, y, w * 0.54 - 6, 17, 12, INK, HORIZONTAL_ALIGNMENT_RIGHT)

func _button(area: Rect2, caption: String, enabled: bool = true) -> void:
	fill(area.position.x, area.position.y, area.size.x, area.size.y, Color(0.10, 0.31, 0.43) if enabled else CARD)
	_label(caption, area.position.x + 6, area.position.y, area.size.x - 12, area.size.y, 12, INK if enabled else MUTED, HORIZONTAL_ALIGNMENT_CENTER)

func _draw() -> void:
	if loot == null or hud == null:
		return
	begin()
	black()
	image(picture, 0, 0, SCREEN.x, SCREEN.y, Color(0.35, 0.35, 0.45))
	fill(12, 12, 344, 456, PANEL)
	if not loot.pending.is_empty():
		_draw_report()
	elif detail_page:
		_draw_history()
	else:
		_draw_equipment()

func _draw_equipment() -> void:
	var items := loot.enemy if opponent_page else loot.gear
	var affinities := loot.enemy_affix if opponent_page else loot.gear_affix
	var tiers := loot.enemy_rarity if opponent_page else loot.gear_rarity
	var masks := loot.enemy_bonus if opponent_page else loot.gear_bonus
	var sets := loot.enemy_set if opponent_page else loot.gear_set
	_header("NEAT / UPGRADES", "Boss equipment" if opponent_page and loot.boss else ("Opponent gear" if opponent_page else "Your equipment"), "Gear: " + Loot.format_power(Loot.mean_power(items)) + " / Stage %d" % (loot.encounter_stage + 1))
	_label("SLOT / AFFINITY", 30, 87, 180, 15, 10, MUTED)
	_label("POWER", 222, 87, 114, 15, 10, MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
	for i in Loot.SLOTS.size():
		var y := 104 + 19 * i
		var tint := RARITY_COLORS[tiers[i]]
		fill(24, y, 320, 18, Color(0.16, 0.23, 0.32) if i == selected_slot else CARD)
		fill(24, y, 3, 18, tint)
		var slot_name := Loot.SLOTS[i] + " / " + Loot.AFFINITIES[affinities[i]]
		if not opponent_page and i == loot.weakest_slot():
			slot_name += " *"
		_label(slot_name, 32, y, 180, 18, 12)
		_label(Loot.format_power(items[i]), 218, y, 118, 18, 12, tint, HORIZONTAL_ALIGNMENT_RIGHT)
	var detail := Loot.RARITIES[tiers[selected_slot]]
	if sets[selected_slot] >= 0:
		detail += " / " + Loot.SETS[sets[selected_slot]]
	var other := loot.gear if opponent_page else loot.enemy
	var difference := items[selected_slot] - other[selected_slot]
	var comparison := "VS EVEN"
	if absf(difference) > 0.00001:
		if absf(difference) < 0.30:
			comparison = "%+.1f%% VS" % ((pow(10.0, difference) - 1.0) * 100.0)
		else:
			comparison = ("+" if difference > 0.0 else "-") + Loot.format_power(absf(difference)) + "X VS"
	fill(24, 262, 320, 42, ROW)
	_label(detail, 31, 264, 172, 16, 12, RARITY_COLORS[tiers[selected_slot]])
	_label(comparison, 209, 264, 127, 16, 11, MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
	var names: Array[String] = []
	for bit in Loot.BONUS_NAMES.size():
		if masks[selected_slot] & (1 << bit):
			names.append(Loot.BONUS_NAMES[bit])
	_label("AFFIX %d/7: " % names.size() + ("NONE" if names.is_empty() else " / ".join(PackedStringArray(names))), 31, 281, 305, 14, 10, INK)
	for bit in Loot.BONUS_NAMES.size():
		fill(32 + bit * 44, 298, 40, 2, RARITY_COLORS[tiers[selected_slot]] if masks[selected_slot] & (1 << bit) else Color(0.20, 0.25, 0.32))
	# Show combat-effective modifiers, not astronomical stored item power.
	var stat := loot.effective_profile(opponent_page)
	var opposing := loot.effective_profile(not opponent_page)
	var attack_ratio := Combat.loot_ratio(stat[1], opposing[2])
	var critical_ratio := Combat.loot_ratio(stat[1], opposing[2], Combat.loot_critical_bonus(stat[4]))
	_pair("MAX HP", "%.2fx" % stat[0], 308, 24, 156)
	_pair("ATK VS", "%.2fx" % pow(10.0, attack_ratio), 308, 188, 156)
	_pair("ARMOUR", "%+.1f%%" % ((1.0 - pow(10.0, -stat[2])) * 100.0), 326, 24, 156)
	_pair("REGEN/S", "%.2f%%" % (Loot.regen_fraction(stat[3]) * 6000.0), 326, 188, 156)
	_pair("CRIT HIT", "%.2fx" % pow(10.0, critical_ratio - attack_ratio), 344, 24, 156)
	_pair("CRIT / DRAIN", "%d%% / %d%%" % [roundi((0.05 + stat[5]) * 100), roundi(stat[6] * 100)], 344, 188, 156)
	var counts := Loot.set_counts(sets)
	_label("SETS: IRON %s   FURY %s   SPIRIT %s" % [_set_progress(counts[0]), _set_progress(counts[1]), _set_progress(counts[2])], 24, 362, 320, 15, 10, MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	var cost := loot.craft_cost(selected_slot)
	var craft_ready := not opponent_page and loot.materials >= cost and not loot.save_error
	if not opponent_page:
		var progress := 1.0 if loot.pity_due() else clampf(float(loot.dry_wins) / float(loot.pity_target()), 0.0, 1.0)
		_label("PITY %d/%d" % [mini(loot.dry_wins, loot.pity_target()), loot.pity_target()], 24, 379, 92, 12, 10, MUTED)
		fill(119, 384, 225, 3, ROW)
		fill(119, 384, 225 * progress, 3, GOLD if loot.pity_due() else ACCENT)
		_label("MATS " + str(loot.materials), 24, 392, 150, 13, 10)
		var reserve := loot.fusion_reserve()
		var budget := "FUSION READY" if reserve < Loot.MATERIAL_LIMIT and loot.materials >= reserve else ("SAVE " + str(maxi(0, reserve - loot.materials)) if reserve < Loot.MATERIAL_LIMIT and not loot.budget_allows(1, reserve) else "RESERVE %d%%" % roundi(loot.reserve_fraction() * 100.0))
		_label(budget, 182, 392, 162, 13, 10, MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
	else:
		_label("Temporary gear for the current opponent", 24, 379, 320, 23, 11, MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	_button(CRAFT_BUTTON, ("C  +%d%% / %d" % [roundi((loot.craft_factor(selected_slot) - 1.0) * 100.0), cost] if craft_ready else "NEED " + str(cost) + " MATS") if not opponent_page else "OPPONENT GEAR", craft_ready)
	_button(SWITCH_BUTTON, "TAB  YOUR GEAR" if opponent_page else "TAB  OPPONENT")
	_label("P: " + (("AUTO " + loot.strategy_name()) if loot.priority < 0 else Loot.AFFINITIES[loot.priority]) + "   UP/DOWN: SLOT", 24, 436, 320, 13, 10, MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	_label("SAVE ERROR" if loot.save_error else "U: CLOSE    H: HISTORY", 24, 450, 320, 13, 11, GOLD if loot.save_error else ACCENT, HORIZONTAL_ALIGNMENT_CENTER)

func _set_progress(count: int) -> String:
	if count >= 8:
		return "8/8"
	return "%d/%d" % [count, 4 if count >= 2 and count < 4 else (8 if count >= 4 else 2)]

func _draw_history() -> void:
	_header("NEAT / UPGRADES", "Loot history", "Lifetime rewards and recent equipment changes")
	_pair("EQUIPPED / SALVAGED", "%d / %d" % [loot.equipped, loot.discarded], 89)
	_pair("CRAFT / FUSE / REFORGE", "%d / %d / %d" % [loot.crafted, loot.fused, loot.reforged], 107)
	_pair("PITY WINS", "%d/%d%s" % [mini(loot.dry_wins, loot.pity_target()), loot.pity_target(), " DUE" if loot.pity_due() else ""], 125)
	_pair("EXPERIENCE", "0" if loot.experience < 0.0 else Loot.format_power(loot.experience), 143)
	_section("RARITY TOTALS", 164)
	for i in Loot.RARITIES.size():
		var y := 182 + 16 * i
		fill(24, y, 320, 15, CARD)
		fill(24, y, 3, 15, RARITY_COLORS[i])
		_label(Loot.RARITIES[i], 32, y, 148, 15, 11, RARITY_COLORS[i])
		_label(str(loot.rarity_drops[i]), 188, y, 148, 15, 11, INK, HORIZONTAL_ALIGNMENT_RIGHT)
	_label("PITY %d / LOSS %d / RELIEF %d" % [loot.live_pity_rewards, loot.loss_streak, loot.drought_materials], 24, 296, 320, 15, 10, MUTED)
	_section("RECENT ACTIVITY", 314)
	for i in mini(7, loot.history.size()):
		var y := 332 + 16 * i
		fill(24, y, 320, 15, CARD)
		_label(loot.history[i], 31, y, 306, 15, 11)
	_label("H: BACK    U: CLOSE    TAB: SWITCH", 24, 449, 320, 14, 11, ACCENT, HORIZONTAL_ALIGNMENT_CENTER)

func _report_count(d: Dictionary, key: String) -> String:
	return str(Value.integer(d.get(key, 0), 0))

func _draw_report() -> void:
	var d := loot.pending
	_header("NEAT / OFFLINE PROGRESS", "Welcome back", "Time away: " + Loot.elapsed_text(Value.integer(d.get("seconds", 0), 0)))
	var before_power := Value.number(d.get("before", 0.0), 0.0)
	var after_power := Value.number(d.get("after", 0.0), 0.0)
	_metric("POWER BEFORE", Loot.format_power(before_power), 24, 90, 156)
	_metric("POWER AFTER", Loot.format_power(after_power), 188, 90, 156, GOLD)
	var power_gain := after_power - before_power
	_label("Power change: " + ("+" if power_gain >= 0.0 else "-") + Loot.format_power(absf(power_gain)) + "X", 24, 128, 320, 16, 12, GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	_section("EARNINGS", 146)
	var xp := Value.number(d.get("xp", -1.0), -1.0)
	_metric("ESTIMATED WINS", _report_count(d, "wins"), 24, 164, 156)
	_metric("EXPERIENCE", "0" if xp < 0.0 else Loot.format_power(xp), 188, 164, 156)
	_metric("EQUIPMENT FOUND", _report_count(d, "drops"), 24, 204, 156)
	_metric("AUTO EQUIPPED", _report_count(d, "upgrades"), 188, 204, 156, ACCENT)
	_pair("SALVAGED", _report_count(d, "discarded"), 242, 24, 156)
	_pair("RARE DROPS", _report_count(d, "rare_drops"), 242, 188, 156)
	_section("UPGRADES & MATERIALS", 262)
	_pair("CRAFTED", _report_count(d, "crafts"), 279, 24, 156)
	_pair("FUSED", _report_count(d, "fusions"), 279, 188, 156)
	_pair("REFORGED", _report_count(d, "reforges"), 297, 24, 156)
	_pair("BOSS / PITY", _report_count(d, "boss_drops") + " / " + _report_count(d, "pity_rewards"), 297, 188, 156)
	_pair("NET MATERIALS", _report_count(d, "materials"), 315)
	if d.has("materials_earned") and d.has("materials_spent") and not Value.flag(d.get("materials_partial", false)):
		_pair("EARNED", _report_count(d, "materials_earned"), 333, 24, 156)
		_pair("SPENT", _report_count(d, "materials_spent"), 333, 188, 156)
	else:
		_label("Legacy report: gross materials unavailable", 24, 333, 320, 17, 10, MUTED)
	_section("BEST EQUIPMENT", 354)
	var slot := Value.integer(d.get("slot", -1), -1)
	fill(24, 372, 320, 38, CARD)
	if slot >= 0 and slot < Loot.SLOTS.size():
		var tier := clampi(Value.integer(d.get("best_tier", 0), 0), 0, Loot.RARITIES.size() - 1)
		fill(24, 372, 3, 38, RARITY_COLORS[tier])
		_label(Loot.RARITIES[tier] + " / " + Loot.SLOTS[slot], 32, 374, 304, 15, 12, RARITY_COLORS[tier])
		_label(Loot.format_power(Value.number(d.get("best", 0.0), 0.0)), 32, 390, 304, 17, 14)
	else:
		_label("No equipment found", 32, 372, 304, 38, 12, MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	_button(REPORT_BUTTON, "CONTINUE", not loot.save_error)
	_label("SAVE ERROR - RESTART SAFELY" if loot.save_error else "ENTER / SPACE OR CLICK TO CONTINUE", 24, 454, 320, 12, 10, GOLD if loot.save_error else MUTED, HORIZONTAL_ALIGNMENT_CENTER)
