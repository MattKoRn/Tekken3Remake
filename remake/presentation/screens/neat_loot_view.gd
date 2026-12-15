extends ScreenCanvas
## Uses the converted original Tekken 3 options background and bitmap fonts.
const Value = preload("res://core/ai/neat_value.gd")
const Loot = preload("res://app/neat_loot.gd")
var loot: Loot
var picture: Texture2D
var showing_menu := false
var opponent_page := false
var detail_page := false
var selected_slot := 0
var report_close_at := 0
var notice: Label
var notice_serial := 0
var notice_start := 0
const NOTICE_MS := 3200
const REPORT_DISPLAY_MS := 15000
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
	notice_serial = loot.notification_serial
	visible = not loot.pending.is_empty()
	if visible:
		report_close_at = Time.get_ticks_msec() + REPORT_DISPLAY_MS
		Log.info("NEAT offline rewards: " + str(loot.pending))

func _process(_delta: float) -> void:
	if loot != null and report_close_at > 0 and Time.get_ticks_msec() >= report_close_at:
		report_close_at = 0
		if not loot.pending.is_empty():
			close_report()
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

func toggle() -> void:
	if not loot.pending.is_empty():
		return
	showing_menu = not showing_menu
	opponent_page = false
	detail_page = false
	visible = showing_menu
	redraw()

func close_report() -> void:
	report_close_at = 0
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
			if r(42, 408, 284, 40).has_point(click.position):
				close_report()
		else:
			if r(25, 108, 318, 144).has_point(click.position) and not detail_page:
				for i in Loot.SLOTS.size():
					if r(25, 108 + 18 * i, 318, 18).has_point(click.position):
						selected_slot = i
			elif r(25, 418, 150, 17).has_point(click.position) and not opponent_page and not detail_page:
				loot.craft(selected_slot)
			elif r(25, 435, 318, 17).has_point(click.position):
				opponent_page = not opponent_page
				detail_page = false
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
	elif detail_page:
		_draw_history()
	else:
		_draw_equipment()

func _draw_equipment() -> void:
	_bar(51)
	centred("BOSS EQUIPMENT" if opponent_page and loot.boss else ("OPPONENT GEAR" if opponent_page else "NEAT EQUIPMENT"), 1, 6, 184, 54)
	var items := loot.enemy if opponent_page else loot.gear
	var affinities := loot.enemy_affix if opponent_page else loot.gear_affix
	var tiers := loot.enemy_rarity if opponent_page else loot.gear_rarity
	var masks := loot.enemy_bonus if opponent_page else loot.gear_bonus
	var sets := loot.enemy_set if opponent_page else loot.gear_set
	_pair("AVERAGE POWER", Loot.format_power(Loot.mean_power(items)), 85)
	if not opponent_page:
		var progress := 1.0 if loot.pity_due() else clampf(float(loot.dry_wins) / float(loot.pity_target()), 0.0, 1.0)
		fill(25, 101, 318, 3, Color(0.20, 0.22, 0.34))
		fill(25, 101, 318 * progress, 3, Color.GOLD if loot.pity_due() else Color.DODGER_BLUE)
	for i in Loot.SLOTS.size():
		var y := 108 + 18 * i
		if i == selected_slot:
			fill(25, y, 318, 18, Color(0.25, 0.26, 0.42, 0.9))
		var tint := RARITY_COLORS[tiers[i]]
		fill(25, y + 1, 318, 16, Color(tint.r, tint.g, tint.b, 0.065))
		fill(27, y + 3, 5, 12, tint)
		var slot_name := Loot.SLOTS[i] + " " + Loot.AFFINITIES[affinities[i]]
		if not opponent_page and i == loot.weakest_slot():
			slot_name += " *"
		text(slot_name, 0, 6, 37, y)
		var value := Loot.format_power(items[i])
		text(value, 0, 7, 341 - text_width(value, 0), y)
	var detail := Loot.RARITIES[tiers[selected_slot]]
	if sets[selected_slot] >= 0:
		detail += " " + Loot.SETS[sets[selected_slot]]
	fill(25, 250, 318, 18, Color(0.12, 0.13, 0.21, 0.8))
	fill(25, 250, 3, 18, RARITY_COLORS[tiers[selected_slot]])
	text(detail, 0, 7, 31, 254)
	var other := loot.gear if opponent_page else loot.enemy
	var difference := items[selected_slot] - other[selected_slot]
	var comparison := "VS EVEN"
	if absf(difference) > 0.00001:
		if absf(difference) < 0.30:
			comparison = "VS %+.1f PCT" % ((pow(10.0, difference) - 1.0) * 100.0)
		else:
			comparison = "VS " + (Loot.format_power(difference) + "X" if absf(difference) < 12.0 else ("HIGHER" if difference > 0.0 else "LOWER"))
	text(comparison, 0, 6, 341 - text_width(comparison, 0), 254)
	var names: Array[String] = []
	for bit in Loot.BONUS_NAMES.size():
		if masks[selected_slot] & (1 << bit):
			names.append(Loot.BONUS_NAMES[bit])
	centred("AFFIX %d/7 " % names.size() + ("NONE" if names.is_empty() else " ".join(PackedStringArray(names))), 0, 6, 184, 270)
	for bit in Loot.BONUS_NAMES.size():
		fill(130 + bit * 16, 280, 14, 3, RARITY_COLORS[tiers[selected_slot]] if masks[selected_slot] & (1 << bit) else Color(0.2, 0.22, 0.3))
	var stat := Loot.profile(items, affinities, masks, sets)
	_pair("HP", Loot.format_power(stat[0]), 286)
	_pair("ATK", Loot.format_power(stat[1]), 301)
	_pair("DEF", Loot.format_power(stat[2]), 316)
	_pair("REGEN", Loot.format_power(stat[3]), 331)
	_pair("CRIT", Loot.format_power(stat[4]), 346)
	centred("CRIT %d DRAIN %d PCT" % [roundi((0.05 + stat[5]) * 100), roundi(stat[6] * 100)], 0, 6, 184, 361)
	var counts := Loot.set_counts(sets)
	centred("IRON %s FURY %s SPIRIT %s" % [_set_progress(counts[0]), _set_progress(counts[1]), _set_progress(counts[2])], 0, 6, 184, 376)
	_pair("MATERIALS", str(loot.materials), 391)
	centred("P PRIORITY " + (("AUTO " + loot.strategy_name()) if loot.priority < 0 else Loot.AFFINITIES[loot.priority]), 0, 6, 184, 403)
	var cost := loot.craft_cost(selected_slot)
	var craft_label := "C +%d PCT / %d" % [roundi((loot.craft_factor(selected_slot) - 1.0) * 100.0), cost] if loot.materials >= cost and not loot.save_error else "NEED %d MATS" % cost
	centred(craft_label if not opponent_page else "TEMPORARY OPPONENT GEAR", 0, 7, 100 if not opponent_page else 184, 420)
	if not opponent_page:
		var reserve := loot.fusion_reserve()
		var budget := "FUSE READY" if reserve < Loot.MATERIAL_LIMIT and loot.materials >= reserve else ("SAVE %d" % maxi(0, reserve - loot.materials) if reserve < Loot.MATERIAL_LIMIT and not loot.budget_allows(1, reserve) else "AUTO %d PCT" % roundi(loot.reserve_fraction() * 100.0))
		text(budget, 0, 6, 341 - text_width(budget, 0), 420)
	centred("U CLOSE TAB SWITCH H HISTORY", 0, 7, 184, 435)
	if loot.save_error:
		centred("LOOT SAVE ERROR", 0, 7, 184, 446)

func _set_progress(count: int) -> String:
	if count >= 8:
		return "8/8"
	return "%d/%d" % [count, 4 if count >= 2 and count < 4 else (8 if count >= 4 else 2)]

func _draw_history() -> void:
	_bar(51)
	centred("LOOT HISTORY", 1, 6, 184, 54)
	_pair("EQUIPPED / SALVAGED", "%d / %d" % [loot.equipped, loot.discarded], 83)
	_pair("CRAFT/FUSE/REFORGE", "%d/%d/%d" % [loot.crafted, loot.fused, loot.reforged], 100)
	_pair("PITY WINS / LIMIT", "%d/%d%s" % [mini(loot.dry_wins, loot.pity_target()), loot.pity_target(), " DUE" if loot.pity_due() else ""], 117)
	_pair("EXPERIENCE", "0" if loot.experience < 0.0 else Loot.format_power(loot.experience), 134)
	for i in Loot.RARITIES.size():
		fill(27, 155 + 16 * i, 5, 12, RARITY_COLORS[i])
		text(Loot.RARITIES[i], 0, 6, 37, 155 + 16 * i)
		var count := str(loot.rarity_drops[i])
		text(count, 0, 7, 341 - text_width(count, 0), 155 + 16 * i)
	centred("PITY %d LOSS %d RELIEF %d" % [loot.live_pity_rewards, loot.loss_streak, loot.drought_materials], 0, 6, 184, 270)
	for i in mini(7, loot.history.size()):
		centred(loot.history[i], 0, 7, 184, 288 + 17 * i)
	centred("H BACK U CLOSE TAB SWITCH", 0, 7, 184, 433)

func _draw_report() -> void:
	var d := loot.pending
	_bar(51)
	centred("OFFLINE RESULTS", 1, 6, 184, 54)
	var material_label := "TIME AWAY"
	if d.has("materials_earned") and not Value.flag(d.get("materials_partial", false)):
		material_label = "MATS +%d / -%d" % [Value.integer(d.get("materials_earned", 0), 0), Value.integer(d.get("materials_spent", 0), 0)]
	centred(material_label, 0, 6, 184, 92)
	centred(Loot.elapsed_text(Value.integer(d.get("seconds", 0), 0)), 0, 7, 184, 117)
	_pair("EST. WINS", str(Value.integer(d.get("wins", 0), 0)), 152)
	var xp := Value.number(d.get("xp", -1.0), -1.0)
	_pair("EXPERIENCE", "0" if xp < 0.0 else Loot.format_power(xp), 176)
	_pair("DROPS", str(Value.integer(d.get("drops", 0), 0)), 200)
	_pair("AUTO EQUIPPED", str(Value.integer(d.get("upgrades", 0), 0)), 224)
	_pair("SALVAGED", str(Value.integer(d.get("discarded", 0), 0)), 248)
	var before_power := Value.number(d.get("before", 0.0), 0.0)
	var after_power := Value.number(d.get("after", 0.0), 0.0)
	_pair("POWER BEFORE", Loot.format_power(before_power), 272)
	_pair("POWER AFTER", Loot.format_power(after_power), 296)
	var power_gain := after_power - before_power
	var gain_label := ("+" if power_gain >= 0.0 else "-") + Loot.format_power(absf(power_gain)) + "X"
	centred("POWER CHANGE " + gain_label, 0, 6, 184, 134)
	_pair("MATERIALS / RARE", "%d / %d" % [Value.integer(d.get("materials", 0), 0), Value.integer(d.get("rare_drops", 0), 0)], 318)
	centred("C %d F %d R %d B %d P %d" % [Value.integer(d.get("crafts", 0), 0), Value.integer(d.get("fusions", 0), 0), Value.integer(d.get("reforges", 0), 0), Value.integer(d.get("boss_drops", 0), 0), Value.integer(d.get("pity_rewards", 0), 0)], 0, 6, 184, 390)
	var slot := Value.integer(d.get("slot", -1), -1)
	if slot >= 0 and slot < Loot.SLOTS.size():
		centred("BEST FOUND " + Loot.RARITIES[clampi(Value.integer(d.get("best_tier", 0), 0), 0, Loot.RARITIES.size() - 1)], 0, 6, 184, 342)
		centred(Loot.SLOTS[slot] + " " + Loot.format_power(Value.number(d.get("best", 0.0), 0.0)), 0, 7, 184, 365)
	else:
		centred("NO EQUIPMENT FOUND", 0, 6, 184, 365)
	_bar(408)
	centred("CONTINUE", 1, 6, 184, 411)
	centred("SAVE ERROR - RESTART SAFELY" if loot.save_error else "ENTER OR AUTO CONTINUE", 0, 7, 184, 438)
