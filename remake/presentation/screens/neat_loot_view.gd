extends ScreenCanvas
## NEAT overlay with bounded, resolution-scaled text and independent layout regions.
const Value = preload("res://core/ai/neat_value.gd")
const Loot = preload("res://app/neat_loot.gd")
const Native = preload("res://presentation/screens/neat_native_theme.gd")
var loot: Loot
var picture: Texture2D
var showing_menu := false
var opponent_page := false
var detail_page := false
var selected_slot := 0
var live_canvas: Control
var live_frame := Rect2()
var live_active := false
var live_lines: Array[String] = []
var notice_alpha := 0.0
var notice_text := ""
var notice_tier := 0
var notice_serial := 0
var notice_start := -1
const NOTICE_MS := 3200
const PANEL := Native.PANEL
const CARD := Native.CARD
const ROW := Native.ROW
const INK := Native.INK
const MUTED := Native.MUTED
const ACCENT := Native.ACCENT
const GOLD := Native.GOLD
const REPORT_BUTTON := Rect2(24, 418, 320, 34)
const SLOT_ROWS := Rect2(24, 104, 320, 152)
const CRAFT_BUTTON := Rect2(24, 407, 156, 27)
const SWITCH_BUTTON := Rect2(188, 407, 156, 27)
const RARITY_COLORS: Array[Color] = [Color.WHITE, Color.GREEN, Color.DODGER_BLUE, Color.MEDIUM_PURPLE, Color.ORANGE, Color.HOT_PINK, Color.GOLD]

func setup(hud_data: HudData, backdrop: Texture2D, model: Loot) -> void:
	setup_canvas(hud_data)
	picture = backdrop
	loot = model
	# Sibling overlay uses the same native glyphs as the menus, but does
	# not participate in the pausing menu's visibility or mouse capture.
	live_canvas = Control.new()
	live_canvas.name = "NEATNativeCombatOverlay"
	live_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	live_canvas.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	live_canvas.z_index = 19
	get_parent().add_child(live_canvas)
	live_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	live_canvas.draw.connect(_draw_live)
	notice_serial = loot.notification_serial
	visible = not loot.pending.is_empty()
	if visible:
		Log.info("NEAT offline rewards: " + str(loot.pending))

func _process(_delta: float) -> void:
	if loot == null or not is_instance_valid(live_canvas):
		return
	var now := Time.get_ticks_msec()
	if notice_serial != loot.notification_serial:
		notice_serial = loot.notification_serial
		# Age notices from the actual event rather than from the first
		# rendered frame, which can be delayed by menus or a stalled frame.
		notice_start = loot.notification_tick
		notice_text = loot.notification_text
		notice_tier = clampi(loot.notification_tier, 0, RARITY_COLORS.size() - 1)
	var elapsed := now - notice_start
	var previous := notice_alpha
	notice_alpha = 0.0 if notice_start < 0 or elapsed >= NOTICE_MS or visible else clampf(minf(float(elapsed) / 160.0, float(NOTICE_MS - elapsed) / 250.0), 0.0, 1.0)
	if previous != notice_alpha or notice_alpha > 0.0:
		live_canvas.queue_redraw()

## Actual fixed-point HP converted to the game's ordinary damage units.
static func hp_text(amount: int) -> String:
	return "%.1f" % (float(amount) / 65536.0)

func update_combat(f: FightState, active: bool, frame: Rect2) -> void:
	if not is_instance_valid(live_canvas):
		return
	live_active = active and not visible and frame.has_area() and f != null and f.loot_attack.size() == 2 and f.fighters.size() >= 2
	live_frame = frame
	live_lines.clear()
	if live_active:
		for i in 2:
			var fighter := f.fighters[i]
			var hit := "HIT: --"
			if f.loot_hit_count[i] > 0:
				hit = ("CRITICAL -" if f.loot_last_critical[i] != 0 else "HIT: -") + hp_text(f.loot_last_hit[i])
			live_lines.append(("%s HP %s / %s" % ["NEAT" if i == 0 else "COM", hp_text(fighter.health), hp_text(fighter.health_max)]))
			live_lines.append(hit)
			live_lines.append("DMG %s / HEAL +%s" % [hp_text(f.loot_damage_total[i]), hp_text(f.loot_heal_total[i])])
			live_lines.append("CRITICAL HITS: %d" % f.loot_critical_hits[i])
	live_canvas.queue_redraw()

func _overlay_rect(frame: Rect2, logical: Rect2) -> Rect2:
	var pixel := frame.size / Vector2(SCREEN)
	return Rect2(frame.position + logical.position * pixel, logical.size * pixel)

func _overlay_text(frame: Rect2, value: String, logical: Rect2, tint: Color = INK, palette: int = 6) -> void:
	Native.draw_cell(live_canvas, hud, value, _overlay_rect(frame, logical), frame.size / Vector2(SCREEN), 0, palette, tint, HORIZONTAL_ALIGNMENT_CENTER)

func _draw_live() -> void:
	if hud == null or visible or not is_instance_valid(live_canvas):
		return
	var frame := live_frame if live_active else layout_box()
	if not frame.has_area():
		return
	var pixel := frame.size / Vector2(SCREEN)
	var edge := maxf(1.0, minf(pixel.x, pixel.y))
	if live_active and live_lines.size() == 8:
		# Below the original fight HUD, divided into two independent columns.
		for i in 2:
			var left := 14.0 + float(i) * 174.0
			var panel := _overlay_rect(frame, Rect2(left, 400, 166, 62))
			Native.bevel(live_canvas, panel, PANEL, edge)
			for j in 4:
				var value := live_lines[i * 4 + j]
				var tint := GOLD if value.begins_with("CRITICAL -") else (MUTED if j >= 2 else INK)
				_overlay_text(frame, value, Rect2(left + 4, 403 + 14 * j, 158, 13), tint)
	if notice_alpha > 0.0:
		var top := 366.0 if live_active else 408.0
		var area := _overlay_rect(frame, Rect2(24, top, 320, 28))
		var colour := RARITY_COLORS[notice_tier]
		Native.bevel(live_canvas, area, Color(PANEL, PANEL.a * notice_alpha), edge, Color(colour, notice_alpha))
		_overlay_text(frame, notice_text, Rect2(30, top + 3, 308, 22), Color(colour, notice_alpha))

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
	var palette := 10 if colour == MUTED else 6
	var cell := r(x, y, w, h)
	var pixel := pt(1, 1) - pt(0, 0)
	Native.draw_cell(target, hud, value, cell, pixel, 1 if nominal >= 18 else 0, palette, colour, align)

func _bevel(x: float, y: float, w: float, h: float, colour: Color, edge: Color = Native.EDGE) -> void:
	Native.bevel(target, r(x, y, w, h), colour, maxf(1.0, pt(1, 0).x - pt(0, 0).x), edge)

## Runtime-only layout probe exercised by the deferred smoke test.
func native_layout_ok() -> bool:
	var cell := Rect2(10, 15, 92, 12)
	var long_text := Native.safe_text("999999999999999999999999999999999999")
	var bounds := Native.fit_cell(long_text.length(), 9, Vector2(10, 16), cell, Vector2.ONE, HORIZONTAL_ALIGNMENT_RIGHT)
	return cell.encloses(bounds) and bounds.has_area() and Native.safe_text("Hp +25%") == "HP +25%"

func _header(kicker: String, heading: String, subtitle: String) -> void:
	_label(kicker, 24, 20, 320, 13, 10, ACCENT)
	gradient(24, 34, 320, 27, Native.SELECT, ROW, ROW, Native.SELECT)
	_label(heading, 30, 34, 308, 27, 22, INK, HORIZONTAL_ALIGNMENT_CENTER)
	_label(subtitle, 24, 62, 320, 17, 11, MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	fill(24, 83, 320, 1, Native.EDGE)

func _section(heading: String, y: float) -> void:
	_label(heading, 24, y, 320, 15, 10, ACCENT)

func _metric(name: String, value: String, x: float, y: float, w: float, colour: Color = INK) -> void:
	_bevel(x, y, w, 36, CARD)
	_label(name, x + 7, y + 2, w - 14, 13, 10, MUTED)
	_label(value, x + 7, y + 15, w - 14, 19, 15, colour)

func _pair(name: String, value: String, y: float, x: float = 24.0, w: float = 320.0) -> void:
	_label(name, x + 6, y, w * 0.44 - 6, 17, 11, MUTED)
	_label(value, x + w * 0.46, y, w * 0.54 - 6, 17, 12, INK, HORIZONTAL_ALIGNMENT_RIGHT)

func _button(area: Rect2, caption: String, enabled: bool = true) -> void:
	_bevel(area.position.x, area.position.y, area.size.x, area.size.y, Native.SELECT if enabled else CARD)
	_label(caption, area.position.x + 6, area.position.y, area.size.x - 12, area.size.y, 12, INK if enabled else MUTED, HORIZONTAL_ALIGNMENT_CENTER)

func _draw() -> void:
	if loot == null or hud == null:
		return
	begin()
	black()
	image(picture, 0, 0, SCREEN.x, SCREEN.y)
	_bevel(12, 12, 344, 456, PANEL)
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
	var subtitle := "Gear: " + Loot.format_power(Loot.mean_power(items)) + " / Stage %d" % (loot.encounter_stage + 1)
	if not opponent_page:
		subtitle = "LV " + Loot.rpg_level_text(loot.experience) + " / " + Loot.rpg_progress_text(loot.experience) + " XP / Gear " + Loot.format_power(Loot.mean_power(items))
	_header("NEAT / UPGRADES", "Boss equipment" if opponent_page and loot.boss else ("Opponent gear" if opponent_page else "Your equipment"), subtitle)
	_label("SLOT / AFFINITY / ILV", 30, 87, 180, 15, 10, MUTED)
	_label("POWER", 222, 87, 114, 15, 10, MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
	for i in Loot.SLOTS.size():
		var y := 104 + 19 * i
		var tint := RARITY_COLORS[tiers[i]]
		fill(24, y, 320, 18, Native.SELECT if i == selected_slot else CARD)
		fill(24, y, 3, 18, tint)
		var slot_name := Loot.SLOTS[i] + " / " + Loot.AFFINITIES[affinities[i]] + " / " + Loot.item_level_text(items[i])
		if not opponent_page and i == loot.weakest_slot():
			slot_name += " *"
		_label(slot_name, 32, y, 180, 18, 12)
		_label(Loot.format_power(items[i]), 218, y, 118, 18, 12, tint, HORIZONTAL_ALIGNMENT_RIGHT)
	var detail := Loot.RARITIES[tiers[selected_slot]] + " ILV " + Loot.item_level_text(items[selected_slot])
	if sets[selected_slot] >= 0:
		detail += " / " + Loot.SETS[sets[selected_slot]]
	var other := loot.gear if opponent_page else loot.enemy
	var difference := items[selected_slot] - other[selected_slot]
	var comparison := "VS EVEN"
	if difference != 0.0:
		if absf(difference) >= Loot.log10(1.005) and absf(difference) < 0.30:
			comparison = "%+.1f%% VS" % ((pow(10.0, difference) - 1.0) * 100.0)
		else:
			comparison = Loot.power_change_text(other[selected_slot], items[selected_slot]) + " VS"
	_bevel(24, 262, 320, 42, ROW)
	_label(detail, 31, 264, 172, 16, 12, RARITY_COLORS[tiers[selected_slot]])
	_label(comparison, 209, 264, 127, 16, 11, MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
	var names: Array[String] = []
	for bit in Loot.BONUS_NAMES.size():
		if masks[selected_slot] & (1 << bit):
			names.append(Loot.BONUS_NAMES[bit])
	_label("AFFIX %d/%d: " % [names.size(), Loot.affix_pool_size(tiers[selected_slot])] + ("NONE" if names.is_empty() else " / ".join(PackedStringArray(names))), 31, 281, 305, 14, 10, INK)
	var pool := Loot.affix_pool_size(tiers[selected_slot])
	var segment := 308.0 / float(pool)
	for bit in pool:
		fill(32.0 + float(bit) * segment, 298, segment - 3.0, 2, RARITY_COLORS[tiers[selected_slot]] if masks[selected_slot] & (1 << bit) else Color(0.20, 0.25, 0.32))
	# Show combat-effective modifiers, not astronomical stored item power.
	var stat := loot.effective_profile(opponent_page)
	var opposing := loot.effective_profile(not opponent_page)
	var attack_ratio := Combat.loot_ratio(stat[1], opposing[2])
	var critical_ratio := Combat.loot_ratio(stat[1], opposing[2], Combat.loot_critical_bonus(stat[4]))
	_pair("MAX HP" if loot.combat_base_health.size() == 2 else "HP POT.", Loot.format_power(Loot.log10(stat[0])) + "X", 308, 24, 156)
	_pair("ATK VS", Loot.format_power(attack_ratio) + "X", 308, 188, 156)
	_pair("ARMOUR", "%+.1f%%" % ((1.0 - pow(10.0, Combat.loot_ratio(0.0, stat[2]))) * 100.0), 326, 24, 156)
	_pair("REGEN/S", "%.2f%%" % (Loot.regen_fraction(stat[3]) * 6000.0), 326, 188, 156)
	_pair("CRIT HIT", Loot.format_power(critical_ratio - attack_ratio) + "X", 344, 24, 156)
	_pair("CRIT / DRAIN", "%d%% / %d%%" % [roundi((0.05 + stat[5]) * 100), roundi(stat[6] * 100)], 344, 188, 156)
	var counts := Loot.set_counts(sets)
	_label("SETS: IRON %s   FURY %s   SPIRIT %s" % [_set_progress(counts[0]), _set_progress(counts[1]), _set_progress(counts[2])], 24, 362, 320, 15, 10, MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	var cost := loot.craft_cost(selected_slot)
	var craft_ready := not opponent_page and loot.can_craft(selected_slot)
	if not opponent_page:
		var progress := loot.pity_progress()
		var pity_label := "PITY READY" if loot.pity_due() else ("PITY %d%%" % floori(progress * 100.0))
		_label(pity_label, 24, 379, 92, 12, 10, GOLD if loot.pity_due() else MUTED)
		fill(119, 384, 225, 3, ROW)
		fill(119, 384, 225 * progress, 3, GOLD if loot.pity_due() else ACCENT)
		_label("MATS " + str(loot.materials), 24, 392, 150, 13, 10)
		var reserve := loot.fusion_reserve()
		var budget := "NO FUSION AVAILABLE"
		if reserve < Loot.MATERIAL_LIMIT:
			if loot.materials >= reserve:
				budget = "FUSION READY"
			elif not loot.budget_allows(1, reserve):
				budget = "SAVE " + str(maxi(0, reserve - loot.materials))
			else:
				budget = "RESERVE %d%%" % roundi(loot.reserve_fraction() * 100.0)
		_label("SAVE ERROR" if loot.save_error else budget, 182, 392, 162, 13, 10, GOLD if loot.save_error else MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
	else:
		_label("Temporary gear for the current opponent", 24, 379, 320, 23, 11, MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	var craft_label := "OPPONENT GEAR"
	if not opponent_page:
		if loot.save_error:
			craft_label = "SAVE ERROR"
		elif not loot.craft_can_improve(selected_slot):
			craft_label = "POWER LIMIT"
		elif not craft_ready:
			craft_label = "NEED " + str(maxi(0, cost - loot.materials)) + " MORE MATS"
		else:
			var next_affix := loot.craft_affix_preview(selected_slot)
			if loot.craft_power(selected_slot) == loot.gear[selected_slot]:
				craft_label = "C " + next_affix + " / " + str(cost)
			else:
				craft_label = "C +%d%%%s / %d" % [roundi((loot.craft_factor(selected_slot) - 1.0) * 100.0), " " + next_affix if not next_affix.is_empty() else "", cost]
	_button(CRAFT_BUTTON, craft_label, craft_ready)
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
	_pair("PITY WINS", "%d/%d%s" % [mini(loot.dry_wins, loot.pity_target()), loot.pity_target(), " DUE" if loot.pity_wins_due() else ""], 125, 24, 156)
	_pair("PITY MATCHES", "%d/%d%s" % [mini(loot.dry_matches, Loot.PITY_MATCH_LIMIT), Loot.PITY_MATCH_LIMIT, " DUE" if loot.pity_matches_due() else ""], 125, 188, 156)
	_pair("LEVEL / NEXT", Loot.rpg_level_text(loot.experience) + " / " + Loot.rpg_progress_text(loot.experience), 143, 24, 156)
	_pair("TOTAL XP", "0" if loot.experience < 0.0 else Loot.format_power(loot.experience), 143, 188, 156)
	_section("RARITY TOTALS", 164)
	for i in Loot.RARITIES.size():
		var y := 182 + 16 * i
		fill(24, y, 320, 15, CARD)
		fill(24, y, 3, 15, RARITY_COLORS[i])
		_label(Loot.RARITIES[i], 32, y, 148, 15, 11, RARITY_COLORS[i])
		_label(str(loot.rarity_drops[i]), 188, y, 148, 15, 11, INK, HORIZONTAL_ALIGNMENT_RIGHT)
	_label("PITY %d / LOSS %d / RELIEF %d" % [loot.live_pity_rewards, loot.loss_streak, loot.drought_materials], 24, 296, 320, 15, 10, MUTED)
	_pair("OFFLINE PITY", loot.offline_pity_text(), 314, 24, 156)
	_pair("ELITE / WORLD", "%d / %d" % [loot.offline_elite_wins, loot.offline_world_wins], 314, 188, 156)
	_section("RECENT ACTIVITY", 330)
	for i in mini(6, loot.history.size()):
		var y := 348 + 16 * i
		fill(24, y, 320, 15, CARD)
		_label(loot.history[i], 31, y, 306, 15, 11)
	_label("H: BACK    U: CLOSE    TAB: SWITCH", 24, 449, 320, 14, 11, ACCENT, HORIZONTAL_ALIGNMENT_CENTER)

func _report_count(d: Dictionary, key: String) -> String:
	return str(Value.integer(d.get(key, 0), 0))

func _draw_report() -> void:
	var d := loot.pending
	var subtitle := "Time away: " + Loot.elapsed_text(Value.integer(d.get("seconds", 0), 0))
	if Value.integer(d.get("penalty_remaining", 0), 0) > 0:
		subtitle += " | COOLDOWN: %ds" % Value.integer(d["penalty_remaining"], 0)
	elif loot.offline_win_carry > 0.0:
		subtitle += " | NEXT FIGHT: %ds" % loot.offline_fight_remaining()
	_header("NEAT / OFFLINE PROGRESS", "Welcome back", subtitle)
	var before_power := Value.number(d.get("before", 0.0), 0.0)
	var after_power := Value.number(d.get("after", 0.0), 0.0)
	_metric("POWER BEFORE", Loot.format_power(before_power), 24, 90, 156)
	_metric("POWER AFTER", Loot.format_power(after_power), 188, 90, 156, GOLD)
	var power_gain := after_power - before_power
	_label("Power change: " + Loot.power_change_text(before_power, after_power), 24, 128, 320, 16, 12, GOLD if power_gain > 0.0 else MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	var earnings_heading := "EARNINGS"
	if d.has("xp_before") and d.has("xp_after"):
		earnings_heading += " / LV " + Loot.rpg_level_text(Value.number(d["xp_before"], -1.0)) + " TO " + Loot.rpg_level_text(Value.number(d["xp_after"], -1.0))
	_section(earnings_heading, 146)
	var xp := Value.number(d.get("xp", -1.0), -1.0)
	var has_losses := d.has("losses")
	var loss_label := "WINS / NEW LOSSES" if Value.flag(d.get("offline_sim_partial", false)) else "WINS / LOSSES"
	_metric(loss_label if has_losses else "ESTIMATED WINS", _report_count(d, "wins") + (" / " + _report_count(d, "losses") if has_losses else ""), 24, 164, 156)
	_metric("EXPERIENCE", "0" if xp < 0.0 else Loot.format_power(xp), 188, 164, 156)
	_metric("DROPS FOUND", _report_count(d, "drops"), 24, 204, 156)
	_metric("AUTO EQUIPPED", _report_count(d, "upgrades"), 188, 204, 156, ACCENT)
	_pair("SALVAGED", _report_count(d, "discarded"), 242, 24, 156)
	_pair("RARE+ DROPS", _report_count(d, "rare_drops"), 242, 188, 156)
	_section("UPGRADES & MATERIALS", 262)
	_pair("CRAFTED", _report_count(d, "crafts"), 279, 24, 156)
	_pair("FUSED", _report_count(d, "fusions"), 279, 188, 156)
	_pair("REFORGED", _report_count(d, "reforges"), 297, 24, 156)
	_pair("BOSS / PITY", _report_count(d, "boss_drops") + " / " + _report_count(d, "pity_rewards"), 297, 188, 156)
	_pair("NET MATERIALS", _report_count(d, "materials"), 315, 24, 156)
	if d.has("penalty_seconds"):
		_pair("KNOWN PENALTY" if Value.flag(d.get("penalty_partial", false)) else "LOSS PENALTY", Loot.elapsed_text(Value.integer(d["penalty_seconds"], 0)), 315, 188, 156)
	if d.has("materials_earned") and d.has("materials_spent") and not Value.flag(d.get("materials_partial", false)):
		_pair("EARNED", _report_count(d, "materials_earned"), 333, 24, 156)
		_pair("SPENT", _report_count(d, "materials_spent"), 333, 188, 156)
	else:
		_label("Gross material totals incomplete", 24, 333, 320, 17, 10, MUTED)
	if Loot.has_boss_breakdown(d):
		var prefix := "KNOWN " if Value.flag(d.get("boss_breakdown_partial", false)) else ""
		_section(prefix + "ELITE W/L " + _report_count(d, "elite_wins") + "/" + _report_count(d, "elite_losses") + " | WORLD W/L " + _report_count(d, "world_wins") + "/" + _report_count(d, "world_losses"), 354)
	else:
		_section("BEST DROP FOUND", 354)
	var slot := Value.integer(d.get("slot", -1), -1)
	_bevel(24, 372, 320, 38, CARD)
	if slot >= 0 and slot < Loot.SLOTS.size():
		var tier := clampi(Value.integer(d.get("best_tier", 0), 0), 0, Loot.RARITIES.size() - 1)
		fill(24, 372, 3, 38, RARITY_COLORS[tier])
		_label("FOUND: " + Loot.RARITIES[tier] + " / " + Loot.SLOTS[slot] + " / ILV " + Loot.item_level_text(Value.number(d.get("best", 0.0), 0.0)), 32, 374, 304, 15, 12, RARITY_COLORS[tier])
		_label(Loot.format_power(Value.number(d.get("best", 0.0), 0.0)), 32, 390, 304, 17, 14)
	else:
		_label("No equipment found", 32, 372, 304, 38, 12, MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	_button(REPORT_BUTTON, "CONTINUE", not loot.save_error)
	_label("SAVE ERROR - RESTART SAFELY" if loot.save_error else "ENTER / SPACE OR CLICK TO CONTINUE", 24, 454, 320, 12, 10, GOLD if loot.save_error else MUTED, HORIZONTAL_ALIGNMENT_CENTER)
