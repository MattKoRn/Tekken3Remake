extends RefCounted
## Global NEAT Arcade equipment. Values are base-10 logarithms of positive
## multipliers, not PlayStation 16.16 health or signed damage integers.
## No gameplay level or rarity ceiling; combat consumes only relative power.
const Value = preload("res://core/ai/neat_value.gd")
const SAVE_NAME := "neat_loot_v1.json"
const SLOTS: Array[String] = ["HEAD", "CHEST", "GLOVES", "BOOTS", "WEAPON", "RING", "AMULET", "RELIC"]
const SUFFIXES: Array[String] = ["", "K", "M", "B", "T", "QA", "QI", "SX", "SP", "OC", "NO", "DC"]
const AFFINITIES: Array[String] = ["HP", "ATK", "DEF", "REGEN", "CRIT"]
const STEAL_CHANCE := 0.02
const LIVE_DROP_CHANCE := 0.12
const OFFLINE_DROP_CHANCE := 0.005
const OFFLINE_EFFICIENCY := 0.25
const HEARTBEAT_MS := 30000
var gear := PackedFloat64Array()
var enemy := PackedFloat64Array()
var gear_affix := PackedInt32Array()
var enemy_affix := PackedInt32Array()
var priority := -1
var rng := RandomNumberGenerator.new()
var experience := -1.0
var live_matches := 0
var live_wins := 0
var match_seconds := 120.0
var equipped := 0
var discarded := 0
var stolen := 0
var pending: Dictionary = {}
var path := ""
var last_seen := 0
var last_heartbeat := 0
var last_match_tick := 0
var save_error := false

func _init(seed_value: int, directory: String = "") -> void:
	rng.seed = seed_value ^ 0x10A7
	gear.resize(SLOTS.size())
	enemy.resize(SLOTS.size())
	gear_affix.resize(SLOTS.size())
	enemy_affix.resize(SLOTS.size())
	for i in SLOTS.size():
		gear_affix[i] = i % AFFINITIES.size()
		enemy_affix[i] = i % AFFINITIES.size()
	last_match_tick = Time.get_ticks_msec()
	if directory.is_empty():
		return
	path = directory.path_join(SAVE_NAME)
	var exists := FileAccess.file_exists(path) or FileAccess.file_exists(path + ".tmp")
	var data := SaveStore.load_document(path)
	if exists and not _restore(data):
		# Never replace an unreadable or unknown-version loot save.
		path = ""
		save_error = true
		Log.warning("NEAT loot: unreadable save; persistence disabled")
		return
	var now := int(Time.get_unix_time_from_system())
	var before := _snapshot()
	if last_seen > 0 and now > last_seen:
		merge_report(offline(now - last_seen))
	last_seen = maxi(now, last_seen)
	if not save():
		_restore(before)
		path = ""
		save_error = true
		Log.warning("NEAT loot: could not commit offline rewards; rewards not claimed")

static func log10(value: float) -> float:
	return log(value) / log(10.0)

static func log_add(a: float, b: float) -> float:
	var hi := maxf(a, b)
	var lo := minf(a, b)
	return hi + log10(1.0 + pow(10.0, lo - hi))

static func mean_power(items: PackedFloat64Array) -> float:
	if items.is_empty():
		return 0.0
	var result := items[0]
	for i in range(1, items.size()):
		result = log_add(result, items[i])
	return result - log10(float(items.size()))

static func suffix(group: int) -> String:
	if group < 0:
		return ""
	if group < SUFFIXES.size():
		return SUFFIXES[group]
	# Spreadsheet-style letters after the conventional suffixes; no terminal tier.
	var n := group - SUFFIXES.size() + 1
	var result := ""
	while n > 0:
		n -= 1
		result = String.chr(65 + n % 26) + result
		n /= 26
	return "X" + result

static func format_power(value: float) -> String:
	if not is_finite(value):
		return "?"
	if value < 0.0:
		return "%.2f" % pow(10.0, value)
	# The scientific fallback also keeps exceptionally long numbers on a PSX screen.
	if value >= 1.0e15:
		return "10^" + str(value)
	var group := floori(value / 3.0)
	var mantissa := pow(10.0, value - float(group) * 3.0)
	if mantissa >= 999.995:
		group += 1
		mantissa /= 1000.0
	return "%.2f%s" % [mantissa, suffix(group)]

static func elapsed_text(seconds: int) -> String:
	var s := maxi(0, seconds)
	return "%dD %02dH %02dM %02dS" % [s / 86400, (s / 3600) % 24, (s / 60) % 60, s % 60]

## Multiplicative bonuses are stored as logs. Each of the eight slots contributes.
## HP and defence represent effective health in the original fixed-size health bar.
static func stats(items: PackedFloat64Array, affixes := PackedInt32Array()) -> PackedFloat64Array:
	var result := PackedFloat64Array([
		(items[0] + items[1]) * 0.5, # health
		(items[2] + items[4]) * 0.5, # attack
		(items[1] + items[3]) * 0.5, # defence
		(items[5] + items[6]) * 0.5, # regeneration
		(items[4] + items[7]) * 0.5, # critical power
	])
	if affixes.size() == items.size():
		for i in items.size():
			var affinity := affixes[i]
			if affinity >= 0 and affinity < result.size():
				result[affinity] += maxf(0.0, items[i]) * 0.0125
	return result

func new_enemy() -> void:
	var average := mean_power(gear)
	var elite := rng.randf() < 0.05
	for i in SLOTS.size():
		var factor := rng.randf_range(1.5, 2.5) if elite else rng.randf_range(0.75, 1.25)
		enemy[i] = average + log10(factor)
		enemy_affix[i] = rng.randi_range(0, AFFINITIES.size() - 1)
	last_match_tick = Time.get_ticks_msec()

func apply_profile(f: FightState) -> void:
	var a := stats(gear, gear_affix)
	var b := stats(enemy, enemy_affix)
	f.loot_attack = PackedFloat64Array([a[1], b[1]])
	f.loot_guard = PackedFloat64Array([(a[0] + a[2]) * 0.5, (b[0] + b[2]) * 0.5])
	f.loot_critical = PackedFloat64Array([a[4], b[4]])
	f.loot_regen = PackedFloat64Array([a[3], b[3]])

func regenerate(f: FightState) -> void:
	if f.round_state != RoundState.FIGHT or f.paused_player != 0 or f.loot_regen.size() != 2:
		return
	for i in 2:
		var fighter := f.fighters[i]
		if fighter.health <= 0 or fighter.health >= fighter.health_max:
			continue
		# Subtract the neutral multiplier, and normalize against the opponent's power.
		var relative := f.loot_regen[i] - f.loot_attack[1 - i]
		if relative <= 0.0:
			continue
		var fraction := (pow(10.0, minf(relative, 6.0)) - 1.0) / 30000.0
		var missing := fighter.health_max - fighter.health
		fighter.health += roundi(minf(float(missing), float(fighter.health_max) * fraction))

## Always keep exactly one best item per slot. Inferior rolls never accumulate.
func score(power: float, affinity: int) -> float:
	return power + (log10(1.15) if priority >= 0 and affinity == priority else 0.0)

func cycle_priority() -> void:
	priority += 1
	if priority >= AFFINITIES.size():
		priority = -1
	heartbeat(true)

func offer(slot: int, power: float, affinity: int = -1) -> bool:
	if slot < 0 or slot >= gear.size() or not is_finite(power) or power < 0.0:
		discarded += 1
		return false
	var kind := slot % AFFINITIES.size() if affinity < 0 or affinity >= AFFINITIES.size() else affinity
	if score(power, kind) > score(gear[slot], gear_affix[slot]):
		gear[slot] = power
		gear_affix[slot] = kind
		equipped += 1
		return true
	discarded += 1
	return false

func add_experience(log_amount: float) -> void:
	experience = log_amount if experience < 0.0 else log_add(experience, log_amount)

func record_result(won: bool) -> void:
	var elapsed := float(Time.get_ticks_msec() - last_match_tick) / 1000.0
	match_seconds = lerpf(match_seconds, clampf(elapsed, 10.0, 1800.0), 0.15)
	live_matches += 1
	if won:
		live_wins += 1
		var average := mean_power(gear)
		add_experience(average + 2.0)
		if rng.randf() < LIVE_DROP_CHANCE:
			offer(rng.randi_range(0, SLOTS.size() - 1), average + log10(rng.randf_range(0.7, 1.4)), rng.randi_range(0, AFFINITIES.size() - 1))
		if rng.randf() < STEAL_CHANCE:
			var slot := rng.randi_range(0, SLOTS.size() - 1)
			stolen += 1
			offer(slot, enemy[slot], enemy_affix[slot])
			Log.info("NEAT loot: stole opponent " + SLOTS[slot])
	heartbeat(true)

## Exact small samples, efficient Poisson/normal approximation for huge absences.
## No frame replay, no brain evaluations, and no maximum offline duration.
func binomial(n: int, p: float) -> int:
	if n <= 0 or p <= 0.0:
		return 0
	if p >= 1.0:
		return n
	if n <= 1000:
		var count := 0
		for i in n:
			if rng.randf() < p:
				count += 1
		return count
	var mean := float(n) * p
	if mean < 30.0:
		var product := 1.0
		var count := 0
		var threshold := exp(-mean)
		while product > threshold:
			product *= rng.randf()
			count += 1
		return clampi(count - 1, 0, n)
	return clampi(roundi(rng.randfn(mean, sqrt(mean * (1.0 - p)))), 0, n)

func offline(seconds: int) -> Dictionary:
	var average := mean_power(gear)
	var win_rate := (float(live_wins) + 1.0) / (float(live_matches) + 2.0)
	var wins := floori(float(seconds) / match_seconds * OFFLINE_EFFICIENCY * win_rate)
	var drops := binomial(wins, OFFLINE_DROP_CHANCE)
	var xp := -1.0
	if wins > 0:
		xp = average + 2.0 + log10(float(wins))
		add_experience(xp)
	var remaining := drops
	var upgrades := 0
	var best := -1.0
	var best_slot := -1
	# Allocate drops by slot and sample the maximum of each slot's rolls in O(8).
	# Every other item in that slot is discarded by the same best-item rule.
	for slot in SLOTS.size():
		var count := remaining if slot == SLOTS.size() - 1 else binomial(remaining, 1.0 / float(SLOTS.size() - slot))
		remaining -= count
		if count == 0:
			continue
		var left := count
		var chosen_power := -INF
		var chosen_affix := -1
		for affinity in AFFINITIES.size():
			var number := left if affinity == AFFINITIES.size() - 1 else binomial(left, 1.0 / float(AFFINITIES.size() - affinity))
			left -= number
			if number == 0:
				continue
			var factor := 0.7 + 0.7 * pow(rng.randf(), 1.0 / float(number))
			var power := average + log10(factor)
			if best_slot < 0 or power > best:
				best = power
				best_slot = slot
			if power >= 0.0 and (chosen_affix < 0 or score(power, affinity) > score(chosen_power, chosen_affix)):
				chosen_power = power
				chosen_affix = affinity
		if chosen_affix >= 0:
			if offer(slot, chosen_power, chosen_affix):
				upgrades += 1
			discarded += count - 1
		else:
			discarded += count
	return {"seconds": seconds, "wins": wins, "drops": drops, "upgrades": upgrades,
		"discarded": drops - upgrades, "xp": xp, "best": best, "slot": best_slot,
		"before": average, "after": mean_power(gear)}

func merge_report(report: Dictionary) -> void:
	if pending.is_empty():
		pending = report
		return
	for key: String in ["seconds", "wins", "drops", "upgrades", "discarded"]:
		pending[key] = Value.integer(pending.get(key, 0), 0) + Value.integer(report.get(key, 0), 0)
	var xp := Value.number(report.get("xp", -1.0), -1.0)
	var old_xp := Value.number(pending.get("xp", -1.0), -1.0)
	if xp >= 0.0:
		pending["xp"] = xp if old_xp < 0.0 else log_add(old_xp, xp)
	if Value.integer(report.get("slot", -1), -1) >= 0 and (Value.integer(pending.get("slot", -1), -1) < 0 or Value.number(report.get("best", -1.0), -1.0) > Value.number(pending.get("best", -1.0), -1.0)):
		pending["best"] = report["best"]
		pending["slot"] = report["slot"]
	pending["after"] = report["after"]

func acknowledge() -> void:
	pending.clear()
	heartbeat(true)

func heartbeat(force: bool = false) -> void:
	if path.is_empty():
		return
	var now_tick := Time.get_ticks_msec()
	if not force and now_tick - last_heartbeat < HEARTBEAT_MS:
		return
	last_heartbeat = now_tick
	last_seen = maxi(last_seen, int(Time.get_unix_time_from_system()))
	if not save():
		save_error = true

func _snapshot() -> Dictionary:
	return {"version": 1, "gear": Array(gear), "affixes": Array(gear_affix), "priority": priority, "experience": experience, "live_matches": live_matches,
		"live_wins": live_wins, "match_seconds": match_seconds, "equipped": equipped, "discarded": discarded,
		"stolen": stolen, "last_seen": last_seen, "pending": pending.duplicate(true)}

func _restore(data: Dictionary) -> bool:
	if Value.integer(data.get("version", 0), 0) != 1:
		return false
	var raw: Variant = data.get("gear")
	if not raw is Array:
		return false
	var items := raw as Array
	if items.size() != SLOTS.size():
		return false
	var values := PackedFloat64Array()
	for item: Variant in items:
		var power := Value.number(item, NAN)
		if not is_finite(power) or power < 0.0:
			return false
		values.append(power)
	var xp := Value.number(data.get("experience", -1.0), NAN)
	var duration := Value.number(data.get("match_seconds", 120.0), NAN)
	if not is_finite(xp) or not is_finite(duration) or duration <= 0.0:
		return false
	var report: Variant = data.get("pending", {})
	if not report is Dictionary:
		return false
	var affinities: Variant = data.get("affixes", Array(gear_affix))
	if not affinities is Array:
		return false
	var kinds := affinities as Array
	if kinds.size() != SLOTS.size():
		return false
	var restored_affixes := PackedInt32Array()
	for item: Variant in kinds:
		var kind := Value.integer(item, -1)
		if kind < 0 or kind >= AFFINITIES.size():
			return false
		restored_affixes.append(kind)
	gear = values
	gear_affix = restored_affixes
	priority = clampi(Value.integer(data.get("priority", -1), -1), -1, AFFINITIES.size() - 1)
	experience = xp
	live_matches = maxi(0, Value.integer(data.get("live_matches", 0), 0))
	live_wins = clampi(Value.integer(data.get("live_wins", 0), 0), 0, live_matches)
	match_seconds = clampf(duration, 10.0, 1800.0)
	equipped = maxi(0, Value.integer(data.get("equipped", 0), 0))
	discarded = maxi(0, Value.integer(data.get("discarded", 0), 0))
	stolen = maxi(0, Value.integer(data.get("stolen", 0), 0))
	last_seen = maxi(0, Value.integer(data.get("last_seen", 0), 0))
	pending = (report as Dictionary).duplicate(true)
	return true

func save() -> bool:
	if path.is_empty():
		return false
	return SaveStore.write_text(path, JSON.stringify(_snapshot()))
