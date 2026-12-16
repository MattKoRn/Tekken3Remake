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
const LIVE_DROP_CHANCE := 0.25
const LIVE_DROP_DROUGHT := 5
const OFFLINE_DROP_CHANCE := 0.03
const OFFLINE_DROP_DROUGHT := 20
const OFFLINE_LOSS_PENALTY := 300
const OFFLINE_MIN_FIGHT_SECONDS := 480
const RPG_XP_BASE_LOG := 3.0 # 1000 * (1.1^level_steps - 1) cumulative XP.
const RPG_LEVEL_STEP := 0.04139268515822507 # log10(1.1)
const RPG_POWER_PER_LEVEL := 0.025
const RPG_LIVE_XP_LOG := 1.3979400086720377 # 25 base XP.
const RPG_OFFLINE_XP_LOG := 0.9030899869919435 # 8 base XP.
const RARITIES: Array[String] = ["COMMON", "UNCOMMON", "RARE", "EPIC", "LEGENDARY", "MYTHIC", "DIVINE"]
const RARITY_WEIGHTS: Array[float] = [0.52, 0.29, 0.13, 0.045, 0.013, 0.0018, 0.0002]
const RARITY_FACTORS: Array[float] = [1.0, 1.12, 1.30, 1.60, 2.15, 3.0, 4.8]
const SETS: Array[String] = ["IRON", "FURY", "SPIRIT"]
const BONUS_NAMES: Array[String] = ["HP", "ATK", "DEF", "REGEN", "CRIT", "CHANCE", "DRAIN", "TITAN", "FURY", "VAMP", "PRECISION"]
const BASE_AFFIX_COUNT := 7
const ITEM_LEVEL_STEP := 0.025 # Each item level represents about 5.9% stored power.
const PITY_WINS := 20
const MATERIAL_LIMIT := 9000000000000000
const HISTORY_LIMIT := 12
const COUNTER_LIMIT := 9000000000000000
const EQUIP_MARGIN := 0.004
const RARITY_DOWNGRADE_MARGIN := 0.008 # Per lost tier; large combat gains can still win.
var reward_summary := ""
const STRATEGIES: Array[String] = ["BALANCED", "ASSAULT", "GUARD", "SUSTAIN"]
const STRATEGY_MATCHES := 40
# Only fight-integrity limits remain: no invulnerability, instant refill or
# signed fixed-point overflow. Stored gear power never has a combat tier cap.
const REGEN_PER_FRAME := 0.08 / 60.0
const MAX_DRAIN := 1.0
const MAX_CRIT_BONUS_CHANCE := 0.95 # 5% base + bonus cannot exceed certainty.
const MAX_FIXED_HP := 0x07FFFFFF
const MAX_FINITE_LOG := 616.0
var encounter_stage := 0
var combat_base_health := PackedInt64Array()
const DIVINE_CRAFT_FACTOR := 1.25
const OFFLINE_CANDIDATES := 3
var boss_matches := 0
var boss_win_rate := 0.5
var offline_win_carry := 0.0 # Legacy key retained; fraction of the unfinished offline fight.
var offline_carry_duration := 0 # Duration locked when that fight started.
var offline_penalty_remaining := 0
var offline_dry_wins := 0
var offline_pity_latched := false # Earned readiness survives live win-rate changes.
var notification_serial := 0
var suppress_live_notice := false # Offline rewards have their own report.
var notification_text := ""
var notification_tier := 0
var notification_tick := -10000
var quiet := false # Synthetic tests only; not serialized.
const ECONOMY_MIN := 0.75
const ECONOMY_TARGET := 0.45 # Salvage materials earned per live match.
var income_ema := ECONOMY_TARGET
var economy_samples := 0
var power_milestone := 0.0 # Highest celebrated whole log10 power; no power reduction on restore.
var encounter_scale := 1.0
var offline_materials_earned := 0 # Lifetime new offline salvage, not a bank balance.
const MIN_PITY_WINS := 12
const PITY_MATCH_LIMIT := 80
var dry_matches := 0
var live_pity_rewards := 0
var reforged := 0
var budget_spends := 0
var loss_streak := 0
var drought_materials := 0
var combat_samples := 0
var survival_ema := 0.5
var enemy_remaining_ema := 0.5
const SPECIALIZE_SAMPLES := 12
const RESERVE_MIN := 0.65
const RESERVE_MAX := 0.85
const DROP_CATCHUP_LIMIT := 0.50
const DROP_PRESSURE_LIMIT := 0.12
const AFFIX_BIAS := 0.35
var spend_ema := 0.0
var spending_samples := 0
const DROUGHT_INTERVAL := 10
const DROUGHT_CAP := 3
const SET_BIAS := 0.65
const OFFLINE_EFFICIENCY := 0.25
const HEARTBEAT_MS := 30000
const AUTO_ACTION_LIMIT := 64
const OFFLINE_ELITE_RATE := 0.006
const OFFLINE_WORLD_RATE := 0.0006
const OFFLINE_ELITE_POWER := 0.35
const OFFLINE_WORLD_POWER := 0.75
const OFFLINE_PITY_WINS := 200
var fused := 0
var auto_crafted := 0
var recent_win_rate := 0.5
var offline_boss_wins := 0 # Includes legacy boss drops and both new classes.
var offline_elite_wins := 0
var offline_world_wins := 0
var offline_pity_rewards := 0
var gear := PackedFloat64Array()
var enemy := PackedFloat64Array()
var gear_affix := PackedInt32Array()
var enemy_affix := PackedInt32Array()
var gear_rarity := PackedInt32Array()
var enemy_rarity := PackedInt32Array()
var gear_bonus := PackedInt32Array()
var enemy_bonus := PackedInt32Array()
var gear_set := PackedInt32Array()
var enemy_set := PackedInt32Array()
var materials := 0
var crafted := 0
var boss_wins := 0
var boss := false
var dry_wins := 0
var history: Array[String] = []
var rarity_drops := PackedInt64Array()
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
	gear_rarity.resize(SLOTS.size())
	enemy_rarity.resize(SLOTS.size())
	gear_bonus.resize(SLOTS.size())
	enemy_bonus.resize(SLOTS.size())
	gear_set.resize(SLOTS.size())
	enemy_set.resize(SLOTS.size())
	gear_set.fill(-1)
	enemy_set.fill(-1)
	rarity_drops.resize(RARITIES.size())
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
	# Preserve the exact legacy document before first migration. Never overwrite this backup.
	if exists and Value.integer(data.get("version", 0), 0) == 1:
		var backup := path + ".pre-rpg.bak"
		if not FileAccess.file_exists(backup):
			var original := path
			if FileAccess.file_exists(path + ".tmp"):
				var temp_data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path + ".tmp"))
				if temp_data is Dictionary and temp_data == data:
					original = path + ".tmp"
			if not SaveStore.write_text(backup, FileAccess.get_file_as_string(original)):
				path = ""
				save_error = true
				Log.warning("NEAT loot: legacy backup failed; persistence disabled")
				return
	# Preserve the last pre-automation RPG document once, before spending materials.
	if exists and Value.integer(data.get("version", 0), 0) == 2 and not data.has("automation"):
		var auto_backup := path + ".pre-auto.bak"
		if not FileAccess.file_exists(auto_backup):
			var source := path
			if FileAccess.file_exists(path + ".tmp"):
				var temp_doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(path + ".tmp"))
				if temp_doc is Dictionary and temp_doc == data:
					source = path + ".tmp"
			if not SaveStore.write_text(auto_backup, FileAccess.get_file_as_string(source)):
				path = ""
				save_error = true
				Log.warning("NEAT loot: automation backup failed; persistence disabled")
				return
	# Keep the exact pre-reforge loot document once. No brain paths are involved.
	if exists and Value.integer(data.get("version", 0), 0) == 2 and data.has("automation"):
		var previous_auto := data["automation"] as Dictionary
		var backup := path + ".pre-reforge.bak"
		if not previous_auto.has("reforged") and not FileAccess.file_exists(backup):
			var source := path
			if FileAccess.file_exists(path + ".tmp"):
				var temp_doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(path + ".tmp"))
				if temp_doc is Dictionary and temp_doc == data:
					source = path + ".tmp"
			if not SaveStore.write_text(backup, FileAccess.get_file_as_string(source)):
				path = ""
				save_error = true
				Log.warning("NEAT loot: reforge backup failed; persistence disabled")
				return
	# Recover a complete interrupted transaction before reusing its temporary file.
	if exists and FileAccess.file_exists(path + ".tmp"):
		var recovered: Variant = JSON.parse_string(FileAccess.get_file_as_string(path + ".tmp"))
		if recovered is Dictionary and recovered == data:
			if DirAccess.rename_absolute(path + ".tmp", path) != OK:
				path = ""
				save_error = true
				Log.warning("NEAT loot: cannot recover pending save; persistence disabled")
				return
	var now := int(Time.get_unix_time_from_system())
	var before := _snapshot()
	# Loading is not a completed fight. A same-second restart or a clock
	# rollback must not spend banked materials or modify unclaimed rewards.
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

## A log-power difference is a ratio, not an additive signed multiplier.
static func power_change_text(before: float, after: float) -> String:
	var delta := after - before
	if not is_finite(delta):
		return "?"
	if delta == 0.0:
		return "UNCHANGED"
	# Don't round a nonzero change to 1.00X or report it as unchanged.
	# Near unity use a signed percentage, with a floor for tiny changes.
	if absf(delta) < log10(1.005):
		var percent := (pow(10.0, delta) - 1.0) * 100.0
		if absf(percent) < 0.01:
			return "+<0.01%" if delta > 0.0 else "-<0.01%"
		return "%+.2f%%" % percent
	if delta < 0.0:
		return "1/" + format_power(-delta) + "X"
	return format_power(delta) + "X"

## Derived from existing log-power; no new persisted item fields.
static func item_level_text(power: float) -> String:
	if not is_finite(power) or power < 0.0:
		return "?"
	if power >= 1.0e12:
		return format_power(log10(power) - log10(ITEM_LEVEL_STEP))
	return str(1 + floori(power / ITEM_LEVEL_STEP + 1.0e-9))

static func affix_pool_size(tier: int) -> int:
	return BONUS_NAMES.size() if tier >= 4 else BASE_AFFIX_COUNT

static func elapsed_text(seconds: int) -> String:
	var s := maxi(0, seconds)
	return "%dD %02dH %02dM %02dS" % [s / 86400, (s / 3600) % 24, (s / 60) % 60, s % 60]

## Multiplicative bonuses are stored as logs. Each of the eight slots contributes.
## HP and defence represent effective health in the original fixed-size health bar.
static func stats(items: PackedFloat64Array, affixes := PackedInt32Array()) -> PackedFloat64Array:
	var result := PackedFloat64Array([
		items[0] * 0.5 + items[1] * 0.5, # health
		items[2] * 0.5 + items[4] * 0.5, # attack
		items[1] * 0.5 + items[3] * 0.5, # defence
		items[5] * 0.5 + items[6] * 0.5, # regeneration
		items[4] * 0.5 + items[7] * 0.5, # critical power
	])
	if affixes.size() == items.size():
		for i in items.size():
			var affinity := affixes[i]
			if affinity >= 0 and affinity < result.size():
				result[affinity] += maxf(0.0, items[i]) * 0.0125
	return result

static func set_counts(sets: PackedInt32Array) -> PackedInt32Array:
	var counts := PackedInt32Array([0, 0, 0])
	for kind in sets:
		if kind >= 0 and kind < counts.size():
			counts[kind] += 1
	return counts

static func profile(items: PackedFloat64Array, affinities: PackedInt32Array, bonuses: PackedInt32Array, sets: PackedInt32Array) -> PackedFloat64Array:
	var result := stats(items, affinities)
	result.append(0.0) # additional critical probability
	result.append(0.0) # lifesteal fraction
	for mask in bonuses:
		for bit in BONUS_NAMES.size():
			if mask & (1 << bit):
				if bit < 5:
					result[bit] += log10(1.08)
				else:
					match bit:
						5:
							result[5] += 0.04
						6:
							result[6] += 0.04
						7: # Titan: health and armour.
							result[0] += log10(1.12)
							result[2] += log10(1.12)
						8: # Fury: attack and critical power.
							result[1] += log10(1.12)
							result[4] += log10(1.12)
						9: # Vampiric: regeneration and lifesteal.
							result[3] += log10(1.12)
							result[6] += 0.06
						10: # Precision: attack and critical chance.
							result[1] += log10(1.08)
							result[5] += 0.06
	var counts := set_counts(sets)
	for kind in counts.size():
		var bonus := 0.0
		if counts[kind] >= 2:
			bonus += log10(1.10)
		if counts[kind] >= 4:
			bonus += log10(1.25)
		if counts[kind] >= 8:
			bonus += log10(1.50)
		match kind:
			0:
				result[0] += bonus
				result[2] += bonus
			1:
				result[1] += bonus
				result[4] += bonus
			2:
				result[3] += bonus
				if bonus > 0.0:
					result[6] += bonus * 0.2
	result[5] = minf(result[5], MAX_CRIT_BONUS_CHANCE)
	result[6] = minf(result[6], MAX_DRAIN)
	return result

func roll_rarity() -> int:
	var roll := rng.randf()
	var cumulative := 0.0
	for tier in RARITY_WEIGHTS.size():
		cumulative += RARITY_WEIGHTS[tier]
		if roll < cumulative:
			return tier
	return RARITIES.size() - 1

## Prefer one useful missing affix on player loot. Opponent rolls stay uniform.
func preferred_affix(mask: int) -> int:
	var order := PackedInt32Array([0, 1, 2, 3, 4, 5, 6])
	if priority >= 0:
		if (mask & (1 << priority)) == 0:
			return priority
	else:
		match effective_strategy():
			1:
				order = PackedInt32Array([1, 4, 5, 0, 2, 3, 6])
			2:
				order = PackedInt32Array([2, 0, 3, 6, 1, 4, 5])
			3:
				order = PackedInt32Array([6, 3, 0, 2, 1, 4, 5])
	var current := profile(gear, gear_affix, gear_bonus, gear_set)
	for bit in order:
		if (mask & (1 << bit)) != 0:
			continue
		if (bit == 5 and current[5] >= MAX_CRIT_BONUS_CHANCE) or (bit == 6 and current[6] >= MAX_DRAIN):
			continue
		return bit
	return -1

func roll_player_bonus(tier: int, existing: int = 0) -> int:
	var mask := roll_bonus(tier)
	if mask == 0 or (priority < 0 and combat_samples < SPECIALIZE_SAMPLES) or rng.randf() >= AFFIX_BIAS:
		return mask
	# Replacement drops pass zero; additive upgrades pass the retained mask.
	# Don't waste a specialization roll on an affix already unlocked.
	var preferred := preferred_affix(existing)
	if preferred < 0 or (mask & (1 << preferred)) != 0:
		return mask
	var base_mask := mask & ((1 << BASE_AFFIX_COUNT) - 1)
	# When possible replace a duplicate base bit, preserving other new gains.
	# Signature bits are never candidates for replacement.
	var candidates := base_mask & existing
	if candidates == 0:
		candidates = base_mask
	if candidates == 0:
		return mask
	var rank := rng.randi_range(0, _bit_count(candidates) - 1)
	for bit in BASE_AFFIX_COUNT:
		if (candidates & (1 << bit)) == 0:
			continue
		if rank == 0:
			return (mask & ~(1 << bit)) | (1 << preferred)
		rank -= 1
	return mask

static func base_affix_count(tier: int) -> int:
	return mini(4, 1 + tier / 2) if tier > 0 else 0

static func signature_affix_count(tier: int) -> int:
	return 0 if tier < 4 else (1 if tier == 4 else 2)

func roll_bonus(tier: int) -> int:
	var mask := 0
	var wanted := base_affix_count(tier)
	for draw in wanted:
		var rank := rng.randi_range(0, BASE_AFFIX_COUNT - draw - 1)
		for bit in BASE_AFFIX_COUNT:
			if mask & (1 << bit):
				continue
			if rank == 0:
				mask |= 1 << bit
				break
			rank -= 1
	# Legendary+ receives a distinct signature affix, Mythic/Divine get two.
	var signatures := signature_affix_count(tier)
	for draw in signatures:
		var rank := rng.randi_range(0, BONUS_NAMES.size() - BASE_AFFIX_COUNT - draw - 1)
		for bit in range(BASE_AFFIX_COUNT, BONUS_NAMES.size()):
			if mask & (1 << bit):
				continue
			if rank == 0:
				mask |= 1 << bit
				break
			rank -= 1
	return mask

static func _bit_count(mask: int) -> int:
	var count := 0
	for bit in BONUS_NAMES.size():
		if mask & (1 << bit):
			count += 1
	return count

func roll_set(tier: int) -> int:
	return rng.randi_range(0, SETS.size() - 1) if tier >= 2 and rng.randf() < 0.45 else -1

## Target a missing piece close to a threshold; never change an existing set.
func preferred_set(slot: int) -> int:
	var counts := set_counts(gear_set)
	if gear_set[slot] >= 0:
		counts[gear_set[slot]] -= 1
	var best := -1
	var best_gap := SLOTS.size() + 1
	var best_count := 0
	for kind in counts.size():
		var count := counts[kind]
		if count == 0:
			continue
		var target := 2 if count < 2 else (4 if count < 4 else 8)
		var gap := target - count
		# Complete a nearby threshold first; only favor the larger
		# existing set when the distance to the next bonus is equal.
		if gap < best_gap or (gap == best_gap and count > best_count):
			best_gap = gap
			best_count = count
			best = kind
	return best

func roll_player_set(slot: int, tier: int) -> int:
	var rolled := roll_set(tier)
	if rolled < 0:
		return -1
	var target := preferred_set(slot)
	return target if target >= 0 and rng.randf() < SET_BIAS else rolled

## Encounter power depends on Arcade stage and slow career progression, NOT
## the player's equipped gear. Old stages remain easier after upgrades.
static func stage_power(stage: int, wins: int) -> float:
	var career := minf(0.45, 0.15 * log10(1.0 + float(maxi(0, wins)) / 50.0))
	return float(clampi(stage, 0, 9)) * 0.10 + career

func new_enemy(stage: int = 0) -> void:
	encounter_stage = clampi(stage, 0, 9)
	boss = rng.randf() < boss_chance()
	encounter_scale = boss_scale() if boss else 1.0
	var baseline := stage_power(encounter_stage, live_wins)
	if boss:
		baseline += 0.18 + log10(encounter_scale)
	if encounter_stage >= 8:
		baseline += 0.12
	for i in SLOTS.size():
		var factor := rng.randf_range(0.85, 1.12)
		enemy[i] = maxf(0.0, baseline + log10(factor))
		enemy_affix[i] = rng.randi_range(0, AFFINITIES.size() - 1)
		enemy_rarity[i] = maxi(3, roll_rarity()) if boss else roll_rarity()
		enemy_bonus[i] = roll_bonus(enemy_rarity[i])
		enemy_set[i] = roll_set(enemy_rarity[i])
	last_match_tick = Time.get_ticks_msec()

## Separate EMA responds to actual boss outcomes only.
func boss_scale() -> float:
	return clampf(1.0 + (boss_win_rate - 0.5) * 0.36, 0.82, 1.18)

## Adjust actual combat modifiers, never the saved gear or original COM tables.
func combat_assist() -> float:
	return clampf((0.5 - recent_win_rate) * 0.20, -0.10, 0.10)

## The logarithmic curve has diminishing gains without an arbitrary plateau.
## Even the largest finite double maps to a finite log; damage resolves in
## log space and saturates against real HP, not an arbitrary stat ceiling.
static func combat_log(raw: float) -> float:
	if is_nan(raw) or raw <= 0.0:
		return 0.0
	if not is_finite(raw):
		return MAX_FINITE_LOG
	return 2.0 * log10(1.0 + raw)

static func hp_multiplier(raw: float) -> float:
	# The largest representable useful multiplier is bounded solely by HP
	# storage; scaled_health applies the actual per-fighter base-dependent limit.
	return pow(10.0, minf(combat_log(raw), log10(float(MAX_FIXED_HP))))

static func scaled_health(base: int, raw: float) -> int:
	if base <= 0:
		return 0
	return maxi(base, roundi(minf(float(MAX_FIXED_HP), float(base) * hp_multiplier(raw))))

static func resize_health(current: int, previous_max: int, next_max: int) -> int:
	if current <= 0 or previous_max <= 0 or next_max <= 0:
		return 0
	return clampi(roundi(float(next_max) * clampf(float(current) / float(previous_max), 0.0, 1.0)), 1, next_max)

## Effective values used by the simulator and the equipment screen.
## HP is a real maximum-health multiplier; defence is independent of HP.
func effective_profile(opponent: bool = false) -> PackedFloat64Array:
	var raw := profile(enemy, enemy_affix, enemy_bonus, enemy_set) if opponent else profile(gear, gear_affix, gear_bonus, gear_set)
	var hp := hp_multiplier(raw[0])
	if combat_base_health.size() == 2:
		var base := combat_base_health[1 if opponent else 0]
		if base > 0:
			hp = float(scaled_health(base, raw[0])) / float(base)
	var result := PackedFloat64Array([hp, combat_log(raw[1]), combat_log(raw[2]), combat_log(raw[3]), combat_log(raw[4]), raw[5], raw[6]])
	if opponent:
		var assist := combat_assist() * (0.5 if boss else 1.0)
		result[1] -= assist
		result[2] -= assist
	return result

func reset_combat_totals(f: FightState) -> void:
	f.loot_damage_total.fill(0)
	f.loot_heal_total.fill(0)
	f.loot_critical_hits.fill(0)
	f.loot_last_hit.fill(0)
	f.loot_last_critical.fill(0)
	f.loot_hit_count.fill(0)

func apply_profile(f: FightState) -> void:
	if f.fighters.size() < 2:
		return
	if f.loot_base_health.size() != 2:
		f.loot_base_health = PackedInt64Array([f.fighters[0].health_max, f.fighters[1].health_max])
	combat_base_health = f.loot_base_health.duplicate()
	var a := effective_profile()
	var b := effective_profile(true)
	for i in 2:
		var fighter := f.fighters[i]
		var base := f.loot_base_health[i]
		var multiplier := a[0] if i == 0 else b[0]
		var next_max := maxi(base, roundi(minf(float(MAX_FIXED_HP), float(base) * multiplier)))
		if next_max > 0 and fighter.health_max != next_max:
			fighter.health = resize_health(fighter.health, fighter.health_max, next_max)
			fighter.health_max = next_max
	f.loot_attack = PackedFloat64Array([a[1], b[1]])
	f.loot_guard = PackedFloat64Array([a[2], b[2]])
	f.loot_critical = PackedFloat64Array([a[4], b[4]])
	f.loot_regen = PackedFloat64Array([a[3], b[3]])
	f.loot_critical_chance = PackedFloat64Array([a[5], b[5]])
	f.loot_lifesteal = PackedFloat64Array([a[6], b[6]])

func regenerate(f: FightState) -> void:
	if f.round_state != RoundState.FIGHT or f.paused_player != 0 or f.loot_regen.size() != 2 or f.fighters.size() < 2:
		return
	for i in 2:
		var fighter := f.fighters[i]
		if fighter.health <= 0 or fighter.health >= fighter.health_max:
			continue
		# Regeneration is a property of your gear, not the enemy's attack.
		var fraction := regen_fraction(f.loot_regen[i])
		var missing := fighter.health_max - fighter.health
		var healed := floori(minf(float(missing), float(fighter.health_max) * fraction))
		fighter.health += healed
		f.loot_heal_total[i] += healed

static func regen_fraction(relative: float) -> float:
	if is_nan(relative) or relative <= 0.0:
		return 0.0
	# Smoothly approach the anti-stalemate rate, not an abrupt stat plateau.
	# Evaluate in reciprocal form so very large logs never overflow.
	var inverse := pow(10.0, -relative)
	return REGEN_PER_FRAME * (1.0 - inverse) / (1.0 + 4.0 * inverse)

## Always keep exactly one best item per slot. Inferior rolls never accumulate.
func score(power: float, affinity: int) -> float:
	return power + (log10(1.15) if priority >= 0 and affinity == priority else 0.0)

func cycle_priority() -> void:
	if save_error:
		return
	priority += 1
	if priority >= AFFINITIES.size():
		priority = -1
	heartbeat(true)

## Compare a candidate against the entire equipped combat profile, including set
## thresholds. No speculative inventory is needed; reject non-improving items.
func strategy_index() -> int:
	return (live_matches / STRATEGY_MATCHES) % STRATEGIES.size()

## Actual end-of-match HP, not synthetic offline wins, guides scoring.
func observe_combat(player_fraction: float, opponent_fraction: float) -> void:
	if not is_finite(player_fraction) or not is_finite(opponent_fraction):
		return
	survival_ema = lerpf(survival_ema, clampf(player_fraction, 0.0, 1.0), 0.08)
	enemy_remaining_ema = lerpf(enemy_remaining_ema, clampf(opponent_fraction, 0.0, 1.0), 0.08)
	combat_samples = count_add(combat_samples, 1)

func effective_strategy() -> int:
	if combat_samples >= SPECIALIZE_SAMPLES:
		if survival_ema < 0.18 and enemy_remaining_ema >= 0.35:
			return 2
		if enemy_remaining_ema > 0.55:
			return 1
		if survival_ema < 0.25:
			return 3
	return strategy_index()

func strategy_name() -> String:
	return STRATEGIES[effective_strategy()] if priority < 0 else AFFINITIES[priority]

func build_delta(candidate: PackedFloat64Array, baseline: PackedFloat64Array) -> float:
	var pressure := 1.0 - recent_win_rate
	var weights := PackedFloat64Array([0.8 + pressure * 0.4, 1.0 + recent_win_rate * 0.4,
		0.8 + pressure * 0.4, 0.25 + pressure * 0.35, 0.45 + recent_win_rate * 0.35,
		0.7, 0.8 + pressure * 0.5])
	# Rotation changes marginal scoring, never existing equipment.
	if priority < 0:
		match effective_strategy():
			1:
				weights[1] *= 1.25
				weights[4] *= 1.25
				weights[5] *= 1.15
			2:
				weights[0] *= 1.25
				weights[2] *= 1.25
			3:
				weights[3] *= 1.25
				weights[6] *= 1.15
	var result := 0.0
	for i in weights.size():
		result += (candidate[i] - baseline[i]) * weights[i]
	return result

func item_score(slot: int, power: float, affinity: int, tier: int, mask: int, set_id: int, baseline := PackedFloat64Array()) -> float:
	if power == gear[slot] and affinity == gear_affix[slot] and mask == gear_bonus[slot] and set_id == gear_set[slot]:
		return -float(maxi(0, gear_rarity[slot] - tier)) * RARITY_DOWNGRADE_MARGIN
	var items := gear.duplicate()
	var affinities := gear_affix.duplicate()
	var bonuses := gear_bonus.duplicate()
	var sets := gear_set.duplicate()
	items[slot] = power
	affinities[slot] = affinity
	bonuses[slot] = mask
	sets[slot] = set_id
	if baseline.is_empty():
		baseline = profile(gear, gear_affix, gear_bonus, gear_set)
	var result := build_delta(profile(items, affinities, bonuses, sets), baseline)
	# Preserve an explicit manual stat preference; neutral uses adaptive weights.
	if priority >= 0:
		result += log10(1.15) * (float(int(affinity == priority)) - float(int(gear_affix[slot] == priority)))
	# Rarity alone cannot cause an upgrade, but downgrades must earn back
	# their lost crafting/fusion value. Prefer retaining near-threshold sets.
	result -= float(maxi(0, gear_rarity[slot] - tier)) * RARITY_DOWNGRADE_MARGIN
	var old_set := gear_set[slot]
	if old_set >= 0 and old_set != set_id:
		var counts := set_counts(gear_set)
		if counts[old_set] in [1, 3, 7]:
			result -= 0.008
	return result

func boss_chance() -> float:
	return clampf(0.025 + recent_win_rate * 0.05, 0.025, 0.075)

## Drought is measured in real matches and wins, never in offline simulations.
func pity_target() -> int:
	var pressure := roundi(clampf(0.5 - recent_win_rate, 0.0, 0.5) * 12.0)
	return clampi(PITY_WINS - pressure - (2 if dry_matches >= 40 else 0), MIN_PITY_WINS, PITY_WINS)

func pity_wins_due() -> bool:
	return dry_wins >= pity_target()

func pity_matches_due() -> bool:
	return dry_matches >= PITY_MATCH_LIMIT

func pity_due() -> bool:
	return pity_wins_due() or pity_matches_due()

## Both drought routes can make the next victory eligible for pity.
func pity_progress() -> float:
	return clampf(maxf(float(dry_wins) / float(pity_target()), float(dry_matches) / float(PITY_MATCH_LIMIT)), 0.0, 1.0)

func offline_pity_target() -> int:
	return OFFLINE_PITY_WINS - roundi(clampf(0.5 - recent_win_rate, 0.0, 0.5) * 100.0)

func offline_pity_due() -> bool:
	return offline_pity_latched or offline_dry_wins >= offline_pity_target()

func offline_pity_text() -> String:
	# A live win can raise the adaptive target after readiness was earned.
	# Show the earned threshold rather than an apparently incomplete meter.
	var target := mini(offline_pity_target(), offline_dry_wins) if offline_pity_latched else offline_pity_target()
	return "%d/%d%s" % [mini(offline_dry_wins, target), target, " READY" if offline_pity_due() else ""]

func live_drop_chance() -> float:
	# Bounded assistance for losing runs and prolonged upgrade droughts.
	return clampf(LIVE_DROP_CHANCE + (0.5 - recent_win_rate) * 0.10 + float(dry_wins) * 0.003 + float(mini(dry_matches, PITY_MATCH_LIMIT)) * 0.0005, 0.15, 0.40)

## Exact JSON-friendly growth for new counters; never lower a legacy value.
static func count_add(current: int, amount: int) -> int:
	if amount <= 0 or current >= COUNTER_LIMIT:
		return current
	return current + mini(amount, COUNTER_LIMIT - current)

func add_materials(amount: int) -> void:
	materials += mini(maxi(0, amount), MATERIAL_LIMIT - materials)

func announce(message: String) -> void:
	if not quiet:
		Log.info(message)

## Single bounded notice; a rarer event survives a burst of lower rarity events.
func notify(message: String, tier: int, ordinary_drop: bool = false) -> void:
	if suppress_live_notice or (tier < 4 and not ordinary_drop) or quiet:
		return
	var now := Time.get_ticks_msec()
	if now - notification_tick < 1800 and tier < notification_tier:
		return
	notification_text = message
	notification_tier = tier
	notification_tick = now
	notification_serial += 1

func check_milestone() -> void:
	var level := floorf(mean_power(gear))
	if not is_finite(level) or level <= power_milestone or level < 1.0:
		return
	power_milestone = level
	var message := "POWER MILESTONE " + format_power(level)
	remember(message)
	notify(message, 6)
	announce("NEAT loot: " + message)

func remember(message: String) -> void:
	history.push_front(message)
	if history.size() > HISTORY_LIMIT:
		history.resize(HISTORY_LIMIT)

func offer(slot: int, power: float, affinity: int = -1, tier: int = 0, mask: int = 0, set_id: int = -1, source: String = "DROP", track: bool = true) -> bool:
	if save_error:
		return false
	if slot < 0 or slot >= gear.size() or not is_finite(power) or power < 0.0 or tier < 0 or tier >= RARITIES.size() or mask < 0 or mask >= (1 << affix_pool_size(tier)) or set_id < -1 or set_id >= SETS.size():
		return false
	var kind := slot % AFFINITIES.size() if affinity < 0 or affinity >= AFFINITIES.size() else affinity
	if track:
		rarity_drops[tier] = count_add(rarity_drops[tier], 1)
	var pity_upgrade := source == "PITY" and power > gear[slot] and kind == gear_affix[slot] and tier >= gear_rarity[slot] and (mask & gear_bonus[slot]) == gear_bonus[slot] and (gear_set[slot] < 0 or set_id == gear_set[slot])
	if pity_upgrade or item_score(slot, power, kind, tier, mask, set_id) > EQUIP_MARGIN:
		# A zero-power set piece is still real equipment, unlike a bare
		# starter slot. Credit its salvage rather than silently losing it.
		if gear[slot] > 0.0 or gear_bonus[slot] != 0 or gear_rarity[slot] > 0 or gear_set[slot] >= 0:
			add_materials(1 + gear_rarity[slot])
		gear[slot] = power
		gear_affix[slot] = kind
		gear_rarity[slot] = tier
		gear_bonus[slot] = mask
		gear_set[slot] = set_id
		equipped = count_add(equipped, 1)
		remember(source + " " + SLOTS[slot] + " " + RARITIES[tier])
		if track:
			announce("NEAT loot: EQUIPPED " + history[0])
			notify("EQUIPPED " + history[0], tier, true)
		return true
	discarded = count_add(discarded, 1)
	add_materials(1 + tier)
	if track:
		remember("SALVAGED " + RARITIES[tier] + " " + SLOTS[slot])
		announce("NEAT loot: " + history[0])
		notify(history[0], tier, true)
	return false

func economy_factor() -> float:
	if economy_samples < 20:
		return 1.0
	return clampf(ECONOMY_MIN + (1.0 - ECONOMY_MIN) * income_ema / ECONOMY_TARGET, ECONOMY_MIN, 1.0)

func update_economy(income: int) -> void:
	economy_samples = count_add(economy_samples, 1)
	income_ema = lerpf(income_ema, clampf(float(income), 0.0, 20.0), 0.04)

func observe_spending(spent: int) -> void:
	spending_samples = count_add(spending_samples, 1)
	spend_ema = lerpf(spend_ema, clampf(float(spent), 0.0, 20.0), 0.04)

func craft_cost(slot: int) -> int:
	if slot < 0 or slot >= SLOTS.size():
		return MATERIAL_LIMIT
	return maxi(1, ceili(float(12 + 6 * gear_rarity[slot]) * economy_factor()))

func craft_factor(slot: int) -> float:
	return DIVINE_CRAFT_FACTOR if gear_rarity[slot] == RARITIES.size() - 1 else 1.15

## The next stored power is unchanged when the normal increment cannot
## be represented. A Divine item can still earn a useful missing affix.
func craft_power(slot: int) -> float:
	var power := gear[slot] + log10(craft_factor(slot))
	return power if is_finite(power) and power > gear[slot] else gear[slot]

func craft_mask(slot: int) -> int:
	var mask := gear_bonus[slot]
	if gear_rarity[slot] == RARITIES.size() - 1:
		# Fully unlocked gear has nothing to preview. Avoid repeated profile
		# construction during automation on mature Divine builds.
		if mask == (1 << BONUS_NAMES.size()) - 1:
			return mask
		var preferred := preferred_affix(mask) if priority >= 0 or combat_samples >= SPECIALIZE_SAMPLES else -1
		if craft_power(slot) == gear[slot]:
			# At the precision limit, only buy a bit that actually improves
			# the current build. Skip numerically invisible stat bonuses.
			var baseline := profile(gear, gear_affix, gear_bonus, gear_set)
			if preferred >= 0 and item_score(slot, gear[slot], gear_affix[slot], gear_rarity[slot], mask | (1 << preferred), gear_set[slot], baseline) > EQUIP_MARGIN:
				return mask | (1 << preferred)
			var best := -1
			var best_gain := EQUIP_MARGIN
			for bit in BONUS_NAMES.size():
				if (mask & (1 << bit)) != 0:
					continue
				var gain := item_score(slot, gear[slot], gear_affix[slot], gear_rarity[slot], mask | (1 << bit), gear_set[slot], baseline)
				if gain > best_gain:
					best = bit
					best_gain = gain
			return mask | (1 << best) if best >= 0 else mask
		if preferred >= 0:
			return mask | (1 << preferred)
		for bit in BONUS_NAMES.size():
			if (mask & (1 << bit)) == 0:
				return mask | (1 << bit)
	return mask

static func added_affix_name(previous: int, next_mask: int) -> String:
	var added := next_mask & ~previous
	for bit in BONUS_NAMES.size():
		if added & (1 << bit):
			return BONUS_NAMES[bit]
	return ""

## The Divine craft preview is deterministic and never spends or rolls RNG.
func craft_affix_preview(slot: int) -> String:
	if slot < 0 or slot >= SLOTS.size():
		return ""
	return added_affix_name(gear_bonus[slot], craft_mask(slot))

## Shared eligibility for manual input, the equipment screen and automation.
func craft_can_improve(slot: int) -> bool:
	if slot < 0 or slot >= SLOTS.size():
		return false
	return craft_power(slot) > gear[slot] or craft_mask(slot) != gear_bonus[slot]

func can_craft(slot: int) -> bool:
	return not save_error and craft_can_improve(slot) and materials >= craft_cost(slot)

func craft(slot: int, persist: bool = true) -> bool:
	if not can_craft(slot):
		return false
	var cost := craft_cost(slot)
	var previous_power := gear[slot]
	var improved := craft_power(slot)
	# Compute the same preview used by eligibility and automation before
	# mutating the slot, so manual crafting cannot change its advertised bit.
	var next_mask := craft_mask(slot)
	materials -= cost
	gear[slot] = improved
	var previous_mask := gear_bonus[slot]
	gear_bonus[slot] = next_mask
	crafted = count_add(crafted, 1)
	var added := added_affix_name(previous_mask, next_mask)
	var action := "DIVINE CRAFT " if gear_rarity[slot] == 6 else "CRAFT "
	if improved == previous_power:
		action = "DIVINE AFFIX "
	var detail := SLOTS[slot] + (" +" + added if not added.is_empty() else "")
	remember(action + detail)
	if not added.is_empty():
		notify("DIVINE AFFIX " + detail, 6)
	if persist:
		# Manual spending is a real economy observation. Automation uses
		# persist=false and records its aggregate once after the live match.
		observe_spending(cost)
		check_milestone()
		heartbeat(true)
	return true

## Fusion consumes salvage materials, never destroys equipped gear, and preserves
## all existing affixes and sets. If the bonus roll is entirely redundant, choose
## one missing eligible bit instead (unless every eligible bit is unlocked).
func fusion_mask(existing: int, tier: int) -> int:
	var combined := existing | roll_player_bonus(tier, existing)
	if combined != existing:
		return combined
	var missing := PackedInt32Array()
	for bit in affix_pool_size(tier):
		if (existing & (1 << bit)) == 0:
			missing.append(bit)
	if not missing.is_empty():
		combined |= 1 << missing[rng.randi_range(0, missing.size() - 1)]
	return combined

## A higher tier adds a bonus roll and a power increase.
func fusion_cost(slot: int) -> int:
	if slot < 0 or slot >= SLOTS.size() or gear_rarity[slot] >= RARITIES.size() - 1:
		return MATERIAL_LIMIT
	return maxi(1, ceili(float(36 + 24 * gear_rarity[slot]) * economy_factor()))

func fuse(slot: int) -> bool:
	if save_error or slot < 0 or slot >= SLOTS.size() or gear_rarity[slot] >= RARITIES.size() - 1:
		return false
	var cost := fusion_cost(slot)
	var tier := gear_rarity[slot] + 1
	var power := gear[slot] + log10(RARITY_FACTORS[tier] / RARITY_FACTORS[tier - 1])
	if materials < cost or not is_finite(power) or power <= gear[slot]:
		return false
	materials -= cost
	gear[slot] = power
	gear_rarity[slot] = tier
	gear_bonus[slot] = fusion_mask(gear_bonus[slot], tier)
	if gear_set[slot] < 0:
		gear_set[slot] = roll_player_set(slot, tier)
	budget_spends = 0
	fused = count_add(fused, 1)
	remember("FUSION " + SLOTS[slot] + " " + RARITIES[tier])
	notify(history[0], tier)
	return true

## Bounded preference for lagging slots.
func slot_weight(slot: int, average: float) -> float:
	var lag := clampf(average - gear[slot], 0.0, 1.0)
	var weakest := gear[weakest_slot()]
	var proximity := 1.0 - clampf(gear[slot] - weakest, 0.0, 1.0)
	return 1.0 + lag * 0.5 + proximity * 0.5

func catchup_chance(average: float) -> float:
	return 0.25 + 0.35 * clampf(average - gear[weakest_slot()], 0.0, 1.0)

func best_craft_slot() -> int:
	var best := -1
	var best_value := 0.0
	var baseline := profile(gear, gear_affix, gear_bonus, gear_set)
	var average := mean_power(gear)
	for slot in SLOTS.size():
		if not can_craft(slot):
			continue
		var power := craft_power(slot)
		var value := item_score(slot, power, gear_affix[slot], gear_rarity[slot],
			craft_mask(slot), gear_set[slot], baseline) * slot_weight(slot, average) / float(craft_cost(slot))
		# Prefer lagging slots when marginal gains are nearly identical.
		# A fixed epsilon must not suppress the first real, positive gain
		# in an advanced build or replace it with a non-improving candidate.
		if value <= 0.0 or not is_finite(value):
			continue
		var tolerance := minf(0.00000001, best_value * 0.01)
		if best < 0 or value > best_value + tolerance or (absf(value - best_value) <= tolerance and slot_is_weaker(slot, best)):
			best = slot
			best_value = value
	return best

## Score the power gain plus a conservative one-new-affix estimate.
## The actual roll can add several bits. Average the possible single-bit
## gains without consuming RNG or pretending to know the next random roll.
func fusion_preview_gain(slot: int, power: float, tier: int, baseline: PackedFloat64Array) -> float:
	var existing := gear_bonus[slot]
	var total := 0.0
	var count := 0
	# A natural signature roll must unlock at least one new signature if
	# it rolls more distinct signatures than the item already has.
	var signature_mask := existing & ~((1 << BASE_AFFIX_COUNT) - 1)
	var first_bit := BASE_AFFIX_COUNT if signature_affix_count(tier) > _bit_count(signature_mask) else 0
	for bit in range(first_bit, affix_pool_size(tier)):
		if (existing & (1 << bit)) != 0:
			continue
		total += item_score(slot, power, gear_affix[slot], tier, existing | (1 << bit), gear_set[slot], baseline)
		count += 1
	if count == 0:
		return item_score(slot, power, gear_affix[slot], tier, existing, gear_set[slot], baseline)
	return total / float(count)

func best_fusion_slot() -> int:
	if save_error or materials < ceili(36.0 * economy_factor()) or gear_rarity.count(6) == SLOTS.size():
		return -1
	var best := -1
	var best_value := 0.0
	var baseline := profile(gear, gear_affix, gear_bonus, gear_set)
	var average := mean_power(gear)
	for slot in SLOTS.size():
		var tier := gear_rarity[slot] + 1
		if tier >= RARITIES.size() or materials < fusion_cost(slot):
			continue
		var power := gear[slot] + log10(RARITY_FACTORS[tier] / RARITY_FACTORS[tier - 1])
		if not is_finite(power) or power <= gear[slot]:
			continue
		var value := fusion_preview_gain(slot, power, tier, baseline) * slot_weight(slot, average) / float(fusion_cost(slot))
		# Use the same relative tolerance as crafting. At extreme power,
		# an absolute epsilon alone can swamp the entire marginal gain.
		if not is_finite(value) or value < 0.0:
			continue
		var tolerance := minf(0.00000001, best_value * 0.01)
		if best < 0 or value > best_value + tolerance or (absf(value - best_value) <= tolerance and slot_is_weaker(slot, best)):
			best = slot
			best_value = value
	return best

## Work is bounded per transaction. Any unspent materials remain for later
## matches; never loop proportional to offline duration or banked materials.
## Reforging adds one useful missing affix on Rare through Mythic gear.
## It never rerolls away existing metadata; Divine crafts already add affixes.
func reforge_cost(slot: int) -> int:
	if slot < 0 or slot >= SLOTS.size() or gear_rarity[slot] < 2 or gear_rarity[slot] >= 6:
		return MATERIAL_LIMIT
	var tier := gear_rarity[slot]
	# One extra affix beyond a naturally rolled item, including signatures.
	# Previously Legendary/Mythic rolls were already at or above their cap.
	if _bit_count(gear_bonus[slot]) >= base_affix_count(tier) + signature_affix_count(tier) + 1:
		return MATERIAL_LIMIT
	return ceili(float(18 + 3 * gear_rarity[slot]) * economy_factor())

func reforge_bit(slot: int, baseline := PackedFloat64Array()) -> int:
	if reforge_cost(slot) == MATERIAL_LIMIT:
		return -1
	if baseline.is_empty():
		baseline = profile(gear, gear_affix, gear_bonus, gear_set)
	var best := -1
	var gain := EQUIP_MARGIN
	for bit in affix_pool_size(gear_rarity[slot]):
		if gear_bonus[slot] & (1 << bit):
			continue
		var candidate := item_score(slot, gear[slot], gear_affix[slot], gear_rarity[slot],
			gear_bonus[slot] | (1 << bit), gear_set[slot], baseline)
		if candidate > gain:
			gain = candidate
			best = bit
	return best

func reforge(slot: int, bit: int, persist: bool = true) -> bool:
	if save_error or slot < 0 or slot >= SLOTS.size() or bit < 0 or bit >= BONUS_NAMES.size():
		return false
	var cost := reforge_cost(slot)
	if bit >= affix_pool_size(gear_rarity[slot]) or cost == MATERIAL_LIMIT or materials < cost or (gear_bonus[slot] & (1 << bit)) != 0:
		return false
	var next_mask := gear_bonus[slot] | (1 << bit)
	if item_score(slot, gear[slot], gear_affix[slot], gear_rarity[slot], next_mask, gear_set[slot]) <= EQUIP_MARGIN:
		return false
	materials -= cost
	gear_bonus[slot] = next_mask
	reforged = count_add(reforged, 1)
	remember("REFORGE " + SLOTS[slot] + " " + BONUS_NAMES[bit])
	notify(history[0], gear_rarity[slot])
	if persist:
		observe_spending(cost)
		heartbeat(true)
	return true

func best_reforge() -> Vector2i:
	var result := Vector2i(-1, -1)
	var best := 0.0
	if save_error or materials < ceili(24.0 * economy_factor()):
		return result
	var baseline := profile(gear, gear_affix, gear_bonus, gear_set)
	var average := mean_power(gear)
	for slot in SLOTS.size():
		var cost := reforge_cost(slot)
		if cost == MATERIAL_LIMIT or materials < cost:
			continue
		var bit := reforge_bit(slot, baseline)
		if bit < 0:
			continue
		var gain := item_score(slot, gear[slot], gear_affix[slot], gear_rarity[slot],
			gear_bonus[slot] | (1 << bit), gear_set[slot], baseline) * slot_weight(slot, average) / float(cost)
		if not is_finite(gain) or gain <= 0.0:
			continue
		var tolerance := minf(0.00000001, best * 0.01)
		if result.x < 0 or gain > best + tolerance or (absf(gain - best) <= tolerance and slot_is_weaker(slot, result.x)):
			best = gain
			result = Vector2i(slot, bit)
	return result

func fusion_reserve() -> int:
	var reserve := MATERIAL_LIMIT
	for slot in SLOTS.size():
		var tier := gear_rarity[slot] + 1
		if tier >= RARITIES.size():
			continue
		var power := gear[slot] + log10(RARITY_FACTORS[tier] / RARITY_FACTORS[tier - 1])
		if is_finite(power) and power > gear[slot]:
			reserve = mini(reserve, fusion_cost(slot))
	return reserve

## Save earlier when income is scarce; relax the threshold when income is healthy.
## Before sufficient live samples, preserve the original 75% reserve rule.
func reserve_fraction() -> float:
	if economy_samples < 20:
		return 0.75
	var pressure := clampf((spend_ema - income_ema) / ECONOMY_TARGET, 0.0, 1.0) * 0.05 if spending_samples >= 20 else 0.0
	return clampf(0.75 + (income_ema / ECONOMY_TARGET - 1.0) * 0.10 - pressure, RESERVE_MIN, RESERVE_MAX)

func reserve_threshold(reserve: int) -> int:
	if reserve == MATERIAL_LIMIT:
		return reserve
	return maxi(1, floori(float(reserve) * reserve_fraction()))

func budget_allows(cost: int, reserve: int) -> bool:
	if cost <= 0 or cost > materials:
		return false
	if reserve == MATERIAL_LIMIT:
		return true
	if budget_spends >= 2 or materials >= reserve_threshold(reserve):
		return false
	return true

func craft_efficiency(slot: int) -> float:
	if slot < 0 or slot >= SLOTS.size():
		return 0.0
	var power := craft_power(slot)
	return item_score(slot, power, gear_affix[slot], gear_rarity[slot], craft_mask(slot), gear_set[slot]) * slot_weight(slot, mean_power(gear)) / float(craft_cost(slot))

func reforge_efficiency(candidate: Vector2i) -> float:
	if candidate.x < 0:
		return 0.0
	var slot := candidate.x
	return item_score(slot, gear[slot], gear_affix[slot], gear_rarity[slot], gear_bonus[slot] | (1 << candidate.y), gear_set[slot]) * slot_weight(slot, mean_power(gear)) / float(reforge_cost(slot))

func automate() -> void:
	if save_error:
		return
	var did_reforge := false
	for action in AUTO_ACTION_LIMIT:
		if materials < ceili(12.0 * economy_factor()):
			break
		var fusion := best_fusion_slot() if materials >= ceili(36.0 * economy_factor()) else -1
		if fusion >= 0 and fuse(fusion):
			continue
		var reserve := fusion_reserve()
		# Reserve for a real, representable fusion; historical counts no longer strand new budgets.
		if reserve < MATERIAL_LIMIT and (budget_spends >= 2 or materials >= reserve_threshold(reserve)):
			break
		var slot := best_craft_slot()
		var candidate := Vector2i(-1, -1) if did_reforge else best_reforge()
		var craft_ok := slot >= 0 and budget_allows(craft_cost(slot), reserve)
		var reforge_ok := candidate.x >= 0 and budget_allows(reforge_cost(candidate.x), reserve)
		if reforge_ok and (not craft_ok or reforge_efficiency(candidate) >= craft_efficiency(slot)):
			if reforge(candidate.x, candidate.y, false):
				did_reforge = true
				budget_spends = mini(2, budget_spends + 1)
				continue
		if not craft_ok or not craft(slot, false):
			break
		auto_crafted = count_add(auto_crafted, 1)
		budget_spends = mini(2, budget_spends + 1)

## Raw power remains the main catch-up criterion. On an exact tie, help
## the lower-rarity or less developed item rather than favoring slot order.
func slot_is_weaker(candidate: int, current: int) -> bool:
	if gear[candidate] != gear[current]:
		return gear[candidate] < gear[current]
	if gear_rarity[candidate] != gear_rarity[current]:
		return gear_rarity[candidate] < gear_rarity[current]
	return _bit_count(gear_bonus[candidate]) < _bit_count(gear_bonus[current])

func weakest_slot() -> int:
	var slot := 0
	for i in range(1, SLOTS.size()):
		if slot_is_weaker(i, slot):
			slot = i
	return slot

## Anchor to current slot and overall power; never let one extreme slot inflate all others.
## Live drought pressure is optional so offline calculations do not consume live assistance.
func drop_base(slot: int, average: float, live: bool = false) -> float:
	var current := gear[slot]
	var catchup := clampf(average - current, 0.0, DROP_CATCHUP_LIMIT)
	var pressure := clampf(float(dry_wins) * 0.006, 0.0, DROP_PRESSURE_LIMIT) if live else 0.0
	var anchor := current + minf(DROP_CATCHUP_LIMIT, catchup + pressure)
	return anchor if is_finite(anchor) else current

## Reward difficulty at encounter start, not the updated rate after the victory.
func drought_rarity_chance() -> float:
	return clampf(float(dry_wins - 6) * 0.0125, 0.0, 0.15)

func boss_reward_factor() -> float:
	return clampf(encounter_scale, 1.0, 1.18)

func boss_reward_materials() -> int:
	return 2 + roundi((boss_reward_factor() - 1.0) * 20.0)

func roll_drop(average: float, minimum_tier: int = 0, guaranteed: bool = false, live: bool = true) -> bool:
	var slot := weakest_slot() if guaranteed else rng.randi_range(0, SLOTS.size() - 1)
	if not guaranteed and rng.randf() < catchup_chance(average):
		var other := rng.randi_range(0, SLOTS.size() - 1)
		if slot_is_weaker(other, slot):
			slot = other
	var tier := maxi(minimum_tier, roll_rarity())
	# Extra Rare-floor chance only during a live upgrade drought; base odds stay documented.
	if live and not guaranteed and dry_wins >= 6 and rng.randf() < drought_rarity_chance():
		tier = maxi(tier, 2)
	var reward_factor := 1.0
	if minimum_tier >= 3 and not guaranteed and boss:
		reward_factor = boss_reward_factor()
		# Harder encounters get an extra chance at Legendary or better.
		if rng.randf() < (reward_factor - 1.0) * 0.5:
			tier = maxi(tier, 4)
	var anchor := drop_base(slot, average, live)
	# Live drops retain catch-up and pity; the level/stage floor rewards progression.
	if live:
		anchor = maxf(anchor, offline_reward_base(encounter_stage, rpg_level_power(experience)))
		anchor += 0.01 * float(encounter_stage)
	var power := maxf(0.0, anchor + log10(rng.randf_range(0.7, 1.4) * RARITY_FACTORS[tier] * reward_factor))
	var affinity := rng.randi_range(0, AFFINITIES.size() - 1)
	# Pity retains the equipped rarity. Roll metadata at that actual tier,
	# without inflating the original power roll or its guaranteed minimum.
	if guaranteed:
		tier = maxi(tier, gear_rarity[slot])
	var mask := roll_player_bonus(tier, gear_bonus[slot] if guaranteed else 0)
	var set_id := roll_player_set(slot, tier)
	if guaranteed:
		# Outscore even the previous item's preferred affinity and set synergy.
		var minimum := gear[slot] + maxf(0.25, gear[slot] * 1.0e-14)
		if not is_finite(minimum) or minimum <= gear[slot]:
			return false # Floating-point ceiling: leave pity due, do not count a phantom drop.
		power = maxf(power, minimum)
		affinity = gear_affix[slot]
		mask |= gear_bonus[slot]
		if gear_set[slot] >= 0:
			set_id = gear_set[slot]
	return offer(slot, power, affinity, tier, mask, set_id, "PITY" if guaranteed else ("BOSS" if boss else "DROP"))

## XP is lifetime log10 XP, with -1 meaning zero. Levels are derived, so
## existing saves need no migration and cannot lose already earned experience.
static func rpg_rank(xp: float) -> float:
	return 0.0 if xp < 0.0 else maxf(0.0, log_add(xp, RPG_XP_BASE_LOG) - RPG_XP_BASE_LOG)

static func rpg_level(xp: float) -> float:
	return 1.0 + floorf(rpg_rank(xp) / RPG_LEVEL_STEP + 1.0e-9)

static func rpg_level_text(xp: float) -> String:
	var rank := rpg_rank(xp)
	if rank >= 1.0e14:
		return format_power(log10(rank) - log10(RPG_LEVEL_STEP))
	return str(int(rpg_level(xp)))

static func rpg_progress_text(xp: float) -> String:
	var rank := rpg_rank(xp)
	if rank >= 1.0e12:
		return "--"
	var steps := rank / RPG_LEVEL_STEP
	var fraction := clampf(steps - floorf(steps + 1.0e-9), 0.0, 1.0)
	# Convert logarithmic progress to the fraction of XP actually earned this level.
	return "%d%%" % clampi(floori((pow(1.1, fraction) - 1.0) * 1000.0), 0, 99)

static func rpg_level_power(xp: float) -> float:
	var rank := rpg_rank(xp)
	if rank >= 1.0e14:
		return rank * (RPG_POWER_PER_LEVEL / RPG_LEVEL_STEP)
	return (rpg_level(xp) - 1.0) * RPG_POWER_PER_LEVEL

static func rpg_difficulty_xp(stage: int) -> float:
	return 1.0 + 0.05 * float(clampi(stage, 0, 9))

func add_experience(log_amount: float) -> void:
	if not is_finite(log_amount) or log_amount < 0.0:
		return
	var before := rpg_level_text(experience)
	experience = log_amount if experience < 0.0 else log_add(experience, log_amount)
	var after := rpg_level_text(experience)
	if after != before:
		remember("RPG LEVEL " + after)
		announce("NEAT RPG level " + after)

func record_result(won: bool, active_seconds: float = -1.0) -> void:
	if save_error:
		return
	var before_equipped := equipped
	var before_discarded := discarded
	var before_materials := materials
	var before_crafted := crafted
	var before_fused := fused
	var before_reforged := reforged
	var elapsed := active_seconds if is_finite(active_seconds) and active_seconds > 0.0 else float(Time.get_ticks_msec() - last_match_tick) / 1000.0
	match_seconds = lerpf(match_seconds, clampf(elapsed, 10.0, 1800.0), 0.15)
	live_matches = count_add(live_matches, 1)
	dry_matches = count_add(dry_matches, 1)
	# Preserve earned offline pity before live performance moves its target.
	offline_pity_latched = offline_pity_due()
	recent_win_rate = lerpf(recent_win_rate, 1.0 if won else 0.0, 0.05)
	offline_pity_latched = offline_pity_due()
	if boss:
		boss_matches = count_add(boss_matches, 1)
		boss_win_rate = lerpf(boss_win_rate, 1.0 if won else 0.0, 0.08)
	if won:
		loss_streak = 0
		live_wins = count_add(live_wins, 1)
		dry_wins = count_add(dry_wins, 1)
		var average := mean_power(gear)
		add_experience(RPG_LIVE_XP_LOG + rpg_rank(experience) + log10(rpg_difficulty_xp(encounter_stage) * (1.25 if boss else 1.0)))
		var improved := false
		if boss:
			boss_wins = count_add(boss_wins, 1)
			add_materials(boss_reward_materials())
			improved = roll_drop(average, 3)
		# The first real victory and each fifth win in an upgrade drought receive a normal roll.
		# Rejected items still count as drops and are salvaged; upgrade pity remains separate.
		elif live_wins == 1 or dry_wins % LIVE_DROP_DROUGHT == 0 or rng.randf() < live_drop_chance():
			improved = roll_drop(average)
		if rng.randf() < (0.20 if boss else STEAL_CHANCE):
			var slot := rng.randi_range(0, SLOTS.size() - 1)
			stolen = count_add(stolen, 1)
			var accepted := offer(slot, maxf(0.0, enemy[slot]), enemy_affix[slot], enemy_rarity[slot], enemy_bonus[slot], enemy_set[slot], "STEAL")
			improved = improved or accepted
			announce("NEAT loot: stole opponent " + SLOTS[slot])
		if not improved and pity_due():
			improved = roll_drop(average, 2, true)
			if improved:
				live_pity_rewards = count_add(live_pity_rewards, 1)
		if improved:
			dry_wins = 0
			dry_matches = 0
	else:
		var previous_streak := loss_streak
		loss_streak = count_add(loss_streak, 1)
		# Small salvage grants for real completed losing streaks, not synthetic wins.
		if loss_streak > previous_streak and loss_streak % DROUGHT_INTERVAL == 0:
			var relief := mini(DROUGHT_CAP, loss_streak / DROUGHT_INTERVAL)
			var bank := materials
			add_materials(relief)
			var credited := materials - bank
			drought_materials = count_add(drought_materials, credited)
			if credited > 0:
				remember("DROUGHT RELIEF +" + str(credited))
	# Capture actual credited income before automation spends it. Net
	# change alone hides salvage or loss relief immediately reinvested.
	var earned := maxi(0, materials - before_materials)
	update_economy(earned)
	var before_automation := materials
	automate()
	var spent := maxi(0, before_automation - materials)
	observe_spending(spent)
	check_milestone()
	var gains := equipped - before_equipped
	var rejects := discarded - before_discarded
	var crafts := crafted - before_crafted
	var promotions := fused - before_fused
	var reforges := reforged - before_reforged
	var outcome := ("BOSS WIN" if boss else "WIN") if won else ("BOSS LOSS" if boss else "LOSS")
	var level_summary := " | LV " + rpg_level_text(experience) + " " + rpg_progress_text(experience) if won else ""
	if gains > 0 or rejects > 0 or crafts > 0 or promotions > 0 or reforges > 0 or earned > 0 or spent > 0 or (won and boss):
		reward_summary = "%s | GEAR +%d SALVAGE %d CRAFT %d FUSE %d REFORGE %d MATS +%d/-%d" % [outcome, gains, rejects, crafts, promotions, reforges, earned, spent] + level_summary
		announce("NEAT loot: " + reward_summary + (" | " + history[0] if not history.is_empty() else ""))
	else:
		reward_summary = outcome + " | NO DROP" + level_summary
		announce("NEAT loot: " + reward_summary + " | live matches %d wins %d" % [live_matches, live_wins])
	heartbeat(true)

## Exact small and sparse samples, normal approximation for dense large batches.
## No frame replay, no brain evaluations, and no maximum offline duration.
func binomial(n: int, p: float) -> int:
	if n <= 0 or p <= 0.0:
		return 0
	if p >= 1.0:
		return n
	if p > 0.5:
		return n - binomial(n, 1.0 - p)
	if n <= 1000:
		var count := 0
		for i in n:
			if rng.randf() < p:
				count += 1
		return count
	var mean := float(n) * p
	if mean < 30.0:
		# Skip geometric gaps between successes: exact sparse binomial
		# sampling instead of a Poisson approximation. Expected work is
		# proportional to the small mean, not the number of encounters.
		# The series avoids cancellation in log(1-p) for tiny probabilities.
		var log_failure := -p * (1.0 + p * (0.5 + p / 3.0)) if p < 0.00001 else log(1.0 - p)
		var remaining := n
		var successes := 0
		while remaining > 0:
			var draw := rng.randf()
			if draw <= 0.0:
				break
			var gap := floorf(log(draw) / log_failure)
			# Compare before converting to an integer: a rare event can
			# have a gap larger than the entire remaining claim.
			if gap >= float(remaining):
				break
			remaining -= int(gap) + 1
			successes += 1
		return successes
	return clampi(roundi(rng.randfn(mean, sqrt(mean * (1.0 - p)))), 0, n)

## All seven equipped combat stats contribute; compare against independent Arcade stages.
## This is a statistical fight model, not a neural evaluation or replay.
static func offline_strength(raw: PackedFloat64Array) -> float:
	return combat_log(raw[0]) * 0.23 + combat_log(raw[1]) * 0.30 + combat_log(raw[2]) * 0.22 + combat_log(raw[3]) * 0.12 + combat_log(raw[4]) * 0.13 + raw[5] * 0.30 + raw[6] * 0.30

## Ten equally likely difficulty bands per offline fight; each includes the
## starting RPG level, independent of the player's equipped power.
func offline_enemy_power(stage: int, level_power: float) -> float:
	return level_power + stage_power(stage, live_wins) + (0.12 if stage >= 8 else 0.0)

func offline_reward_base(stage: int, level_power: float) -> float:
	# A harder defeated opponent has a better drop-power distribution.
	# No equipped-item anchor for ordinary offline drops.
	return level_power + 0.75 * stage_power(stage, live_wins) + (0.12 if stage >= 8 else 0.0)

func offline_win_weights(level_power: float, extra_power: float = 0.0) -> PackedFloat64Array:
	var power := offline_strength(profile(gear, gear_affix, gear_bonus, gear_set))
	var skill := (recent_win_rate - 0.5) * 0.35
	var weights := PackedFloat64Array()
	for stage in 10:
		var opponent := combat_log(offline_enemy_power(stage, level_power) + extra_power + 0.04)
		weights.append(clampf(0.5 + 0.35 * tanh((power - opponent) * 2.0 + skill), 0.15, 0.85))
	return weights

static func offline_weight_sum(weights: PackedFloat64Array) -> float:
	var total := 0.0
	for weight in weights:
		total += weight
	return total

static func offline_class_win_rates(normal: PackedFloat64Array, elite: PackedFloat64Array, world: PackedFloat64Array) -> PackedFloat64Array:
	return PackedFloat64Array([
		(1.0 - OFFLINE_ELITE_RATE - OFFLINE_WORLD_RATE) * offline_weight_sum(normal) / 10.0,
		OFFLINE_ELITE_RATE * offline_weight_sum(elite) / 10.0,
		OFFLINE_WORLD_RATE * offline_weight_sum(world) / 10.0])

func offline_win_probability() -> float:
	var level_power := rpg_level_power(experience)
	var rates := offline_class_win_rates(offline_win_weights(level_power), offline_win_weights(level_power, OFFLINE_ELITE_POWER), offline_win_weights(level_power, OFFLINE_WORLD_POWER))
	return clampf(offline_weight_sum(rates), 0.15, 0.85)

## Conditional multinomial class assignment, conserving wins and losses from the
## existing elapsed-time scheduler (all classes have the same fight duration).
func offline_class_counts(count: int, rates: PackedFloat64Array) -> PackedInt64Array:
	var total := offline_weight_sum(rates)
	var worlds := binomial(count, rates[2] / maxf(1.0e-12, total))
	var elites := binomial(count - worlds, rates[1] / maxf(1.0e-12, total - rates[2]))
	return PackedInt64Array([count - worlds - elites, elites, worlds])

## Conditional on winning: harder bands are less frequent among victories.
## Marginalizing the independent difficulty roll makes batched win counts
## equivalent to independently rolling a band and then its win probability.
func offline_reward_stage(weights: PackedFloat64Array) -> int:
	return offline_stage_for_draw(weights, rng.randf() * offline_weight_sum(weights))

## Use half-open weighted intervals. At either RNG endpoint a band with
## zero probability must never be selected, including a trailing zero.
static func offline_stage_for_draw(weights: PackedFloat64Array, draw: float) -> int:
	var last_positive := 0
	for stage in weights.size():
		var weight := weights[stage]
		if weight <= 0.0:
			continue
		last_positive = stage
		if draw < weight:
			return stage
		draw -= weight
	return last_positive

## Maximum of a group of independent (difficulty, uniform power factor)
## rolls. Invert the one-drop mixture CDF at U^(1/n), rather than pairing a
## maximum factor with a single random difficulty. Work stays bounded.
func offline_group_power(weights: PackedFloat64Array, level_power: float, extra: float, tier: int, count: int) -> float:
	if count <= 1:
		var factor := rng.randf_range(0.7, 1.4) * RARITY_FACTORS[tier]
		return maxf(0.0, offline_reward_base(offline_reward_stage(weights), level_power) + extra + log10(factor))
	var target := pow(rng.randf(), 1.0 / float(count))
	var offsets := PackedFloat64Array()
	var rarity_log := log10(RARITY_FACTORS[tier])
	var total := offline_weight_sum(weights)
	var lower := INF
	var upper := -INF
	for stage in weights.size():
		# Solve in small offsets to retain precision at extreme RPG levels.
		var offset := offline_reward_base(stage, 0.0) + rarity_log
		offsets.append(offset)
		if weights[stage] > 0.0:
			lower = minf(lower, offset + log10(0.7))
			upper = maxf(upper, offset + log10(1.4))
	if total <= 0.0:
		return maxf(0.0, level_power + extra + rarity_log)
	for iteration in 32:
		var mid := (lower + upper) * 0.5
		var cumulative := 0.0
		for stage in weights.size():
			var factor := pow(10.0, mid - offsets[stage])
			cumulative += weights[stage] * clampf((factor - 0.7) / 0.7, 0.0, 1.0)
		if cumulative < target * total:
			lower = mid
		else:
			upper = mid
	return maxf(0.0, level_power + extra + (lower + upper) * 0.5)

static func offline_xp_factor(weights: PackedFloat64Array) -> float:
	var total := 0.0
	for stage in weights.size():
		total += weights[stage] * rpg_difficulty_xp(stage)
	return total / maxf(0.001, offline_weight_sum(weights))

static func offline_fight_duration(live_seconds: float) -> int:
	return maxi(OFFLINE_MIN_FIGHT_SECONDS, roundi(clampf(live_seconds, 10.0, 1800.0) / OFFLINE_EFFICIENCY))

func offline_fight_remaining() -> int:
	var duration := offline_carry_duration if offline_carry_duration > 0 else offline_fight_duration(match_seconds)
	return duration - clampi(roundi(offline_win_carry * float(duration)), 0, duration - 1)

## Spend real elapsed seconds on fights and exactly 300 seconds on each loss.
## Large absences use batches small enough to fit even if every fight loses.
## The final few fights are sampled individually; an unfinished penalty is saved.
func offline_schedule(seconds: int, probability: float, fight_seconds: int) -> Dictionary:
	fight_seconds = maxi(OFFLINE_MIN_FIGHT_SECONDS, fight_seconds)
	var budget := maxi(0, seconds)
	var paid := mini(budget, offline_penalty_remaining)
	budget -= paid
	offline_penalty_remaining -= paid
	var wins := 0
	var losses := 0
	if offline_penalty_remaining == 0:
		# A live match can change the estimated length of future fights.
		# Finish the already-started fight at its original duration first.
		var current_duration := offline_carry_duration if offline_win_carry > 0.0 and offline_carry_duration > 0 else fight_seconds
		budget += clampi(roundi(offline_win_carry * float(current_duration)), 0, current_duration - 1)
		while budget >= current_duration:
			var batch := budget / (fight_seconds + OFFLINE_LOSS_PENALTY) if current_duration == fight_seconds else 1
			if batch > 1:
				var batch_wins := binomial(batch, probability)
				var batch_losses := batch - batch_wins
				wins += batch_wins
				losses += batch_losses
				var cost := batch_losses * OFFLINE_LOSS_PENALTY
				budget -= batch * fight_seconds + cost
				paid += cost
			else:
				budget -= current_duration
				if probability >= 1.0 or (probability > 0.0 and rng.randf() < probability):
					wins += 1
				else:
					losses += 1
					var cost := mini(budget, OFFLINE_LOSS_PENALTY)
					budget -= cost
					paid += cost
					offline_penalty_remaining = OFFLINE_LOSS_PENALTY - cost
			current_duration = fight_seconds
		offline_win_carry = float(budget) / float(current_duration)
		offline_carry_duration = current_duration if budget > 0 else 0
	return {"wins": wins, "losses": losses, "penalty_seconds": losses * OFFLINE_LOSS_PENALTY, "penalty_paid": paid, "penalty_remaining": offline_penalty_remaining}

## Report the strongest raw drop, with rarity as the equal-power tiebreak.
## This is independent of whether the item improved the whole equipped build.
static func better_report_drop(power: float, tier: int, best: float, best_tier: int, best_slot: int) -> bool:
	return best_slot < 0 or power > best or (power == best and tier > best_tier)

func offline(seconds: int) -> Dictionary:
	var average := mean_power(gear)
	var xp_before := experience
	var level_power := rpg_level_power(xp_before)
	seconds = maxi(0, seconds)
	if save_error or seconds == 0:
		return {"seconds": seconds, "wins": 0, "losses": 0, "penalty_seconds": 0, "penalty_paid": 0, "penalty_remaining": offline_penalty_remaining, "drops": 0, "upgrades": 0, "discarded": 0,
			"boss_drops": 0, "elite_wins": 0, "elite_losses": 0, "world_wins": 0, "world_losses": 0, "pity_rewards": 0, "crafts": 0, "fusions": 0, "reforges": 0,
			"xp": -1.0, "xp_before": xp_before, "xp_after": xp_before, "best": -1.0, "slot": -1, "best_tier": 0, "rare_drops": 0,
			"before": average, "after": average, "materials": 0, "materials_earned": 0,
			"materials_spent": 0, "win_carry": offline_win_carry}
	# Preserve any existing live notice, but don't enqueue offline drops,
	# promotions or milestones into the live overlay.
	var previous_notice_state := suppress_live_notice
	suppress_live_notice = true
	var fight_seconds := offline_fight_duration(match_seconds)
	var weights := offline_win_weights(level_power)
	var elite_weights := offline_win_weights(level_power, OFFLINE_ELITE_POWER)
	var world_weights := offline_win_weights(level_power, OFFLINE_WORLD_POWER)
	var rates := offline_class_win_rates(weights, elite_weights, world_weights)
	var schedule := offline_schedule(seconds, clampf(offline_weight_sum(rates), 0.15, 0.85), fight_seconds)
	var wins := Value.integer(schedule["wins"], 0)
	var losses := Value.integer(schedule["losses"], 0)
	var previous_offline_dry := offline_dry_wins
	offline_dry_wins = count_add(offline_dry_wins, wins)
	# Class assignment is conditional on the simulated result, not an extra
	# post-win boss roll. Defeats of any class already paid the cooldown.
	var victories := offline_class_counts(wins, rates)
	var defeat_rates := PackedFloat64Array([1.0 - OFFLINE_ELITE_RATE - OFFLINE_WORLD_RATE - rates[0], OFFLINE_ELITE_RATE - rates[1], OFFLINE_WORLD_RATE - rates[2]])
	var defeats := offline_class_counts(losses, defeat_rates)
	var elite_drops := victories[1]
	var world_drops := victories[2]
	var boss_drops := elite_drops + world_drops
	var normal_drops := binomial(victories[0], OFFLINE_DROP_CHANCE)
	# Crossing a twenty-win upgrade-drought boundary cannot produce an empty batch.
	# Use the persisted drought rather than claim length, so short claims also accumulate.
	if wins > 0 and normal_drops == 0 and boss_drops == 0 and offline_dry_wins / OFFLINE_DROP_DROUGHT > previous_offline_dry / OFFLINE_DROP_DROUGHT:
		normal_drops = 1
	var drops := normal_drops + boss_drops
	offline_boss_wins = count_add(offline_boss_wins, boss_drops)
	offline_elite_wins = count_add(offline_elite_wins, elite_drops)
	offline_world_wins = count_add(offline_world_wins, world_drops)
	var crafted_before := crafted
	var fused_before := fused
	var reforged_before := reforged
	var xp := -1.0
	if wins > 0:
		var weighted_xp := float(victories[0]) * offline_xp_factor(weights) + float(elite_drops) * 1.5 * offline_xp_factor(elite_weights) + float(world_drops) * 3.0 * offline_xp_factor(world_weights)
		xp = RPG_OFFLINE_XP_LOG + rpg_rank(xp_before) + log10(weighted_xp)
		add_experience(xp)
	var materials_before := materials
	var remaining := normal_drops
	var remaining_elite := elite_drops
	var remaining_world := world_drops
	var upgrades := 0
	var rare_drops := 0
	var best := -1.0
	var best_slot := -1
	var best_tier := 0
	# Fixed start-of-claim slot weights. No duration-proportional inventory.
	var shares := PackedFloat64Array()
	var remaining_weight := 0.0
	for slot in SLOTS.size():
		var weight := slot_weight(slot, average)
		shares.append(weight)
		remaining_weight += weight
	# Up to three independent candidate groups per slot and rarity.
	for slot in SLOTS.size():
		if remaining == 0 and remaining_elite == 0 and remaining_world == 0:
			break
		var share := clampf(shares[slot] / remaining_weight, 0.0, 1.0)
		remaining_weight -= shares[slot]
		var ordinary := remaining if slot == SLOTS.size() - 1 else binomial(remaining, share)
		var elites := remaining_elite if slot == SLOTS.size() - 1 else binomial(remaining_elite, share)
		var worlds := remaining_world if slot == SLOTS.size() - 1 else binomial(remaining_world, share)
		remaining -= ordinary
		remaining_elite -= elites
		remaining_world -= worlds
		var count := ordinary + elites + worlds
		if count == 0:
			continue
		var salvage := 0
		var chosen: Dictionary = {}
		var chosen_score := -INF
		var baseline := profile(gear, gear_affix, gear_bonus, gear_set)
		# Keep class groups separate so a world-boss drop always has its own
		# rarity floor and reward power, even in a century-long batch.
		for kind in 3:
			var left := ordinary if kind == 0 else (elites if kind == 1 else worlds)
			var floor_tier := 0 if kind == 0 else (3 if kind == 1 else 5)
			var class_weights := weights if kind == 0 else (elite_weights if kind == 1 else world_weights)
			var extra := 0.0 if kind == 0 else (OFFLINE_ELITE_POWER if kind == 1 else OFFLINE_WORLD_POWER)
			var weight_left := 1.0
			for tier in RARITIES.size():
				if left == 0:
					break
				if tier < floor_tier:
					continue
				var tier_weight := RARITY_WEIGHTS[tier]
				if tier == floor_tier:
					for lower in floor_tier:
						tier_weight += RARITY_WEIGHTS[lower]
				var probability := clampf(tier_weight / maxf(1.0e-12, weight_left), 0.0, 1.0)
				var number := left if tier == RARITIES.size() - 1 else binomial(left, probability)
				left -= number
				weight_left -= tier_weight
				if number == 0:
					continue
				rarity_drops[tier] = count_add(rarity_drops[tier], number)
				if tier >= 2:
					rare_drops += number
				salvage += number * (1 + tier)
				var groups := mini(OFFLINE_CANDIDATES, number)
				if offline_reward_base(9, level_power) + extra + log10(1.4 * RARITY_FACTORS[tier]) + 0.5 < gear[slot]:
					groups = 1
				for group in groups:
					var group_size := number / groups + (1 if group < number % groups else 0)
					var power := offline_group_power(class_weights, level_power, extra, tier, group_size)
					var affinity := rng.randi_range(0, AFFINITIES.size() - 1)
					var mask := roll_player_bonus(tier)
					var set_id := roll_player_set(slot, tier)
					if better_report_drop(power, tier, best, best_tier, best_slot):
						best = power
						best_slot = slot
						best_tier = tier
					var candidate_score := item_score(slot, power, affinity, tier, mask, set_id, baseline)
					if chosen.is_empty() or candidate_score > chosen_score:
						chosen_score = candidate_score
						chosen = {"power": power, "affinity": affinity, "tier": tier, "mask": mask, "set": set_id}
		if not chosen.is_empty():
			var tier := Value.integer(chosen["tier"], 0)
			if offer(slot, Value.number(chosen["power"], NAN), Value.integer(chosen["affinity"], -1), tier, Value.integer(chosen["mask"], 0), Value.integer(chosen["set"], -1), "OFFLINE", false):
				upgrades += 1
			discarded = count_add(discarded, count - 1)
			add_materials(salvage - (1 + tier))
	var pity := 0
	offline_pity_latched = offline_pity_due()
	if wins > 0 and offline_pity_latched and upgrades == 0:
		var slot := weakest_slot()
		if roll_drop(average, 2, true, false):
			pity = 1
			offline_pity_rewards = count_add(offline_pity_rewards, 1)
			if better_report_drop(gear[slot], gear_rarity[slot], best, best_tier, best_slot):
				best = gear[slot]
				best_slot = slot
				best_tier = gear_rarity[slot]
			drops += 1
			upgrades += 1
			rare_drops += 1
	if upgrades > 0:
		offline_dry_wins = 0
		offline_pity_latched = false
	var materials_earned := materials - materials_before
	offline_materials_earned = count_add(offline_materials_earned, materials_earned)
	var bank_before_auto := materials
	if wins > 0:
		automate()
		check_milestone()
	suppress_live_notice = previous_notice_state
	return {"seconds": seconds, "wins": wins, "losses": losses,
		"penalty_seconds": Value.integer(schedule["penalty_seconds"], 0), "penalty_paid": Value.integer(schedule["penalty_paid"], 0),
		"penalty_remaining": offline_penalty_remaining, "drops": drops, "upgrades": upgrades,
		"boss_drops": boss_drops, "elite_wins": elite_drops, "elite_losses": defeats[1], "world_wins": world_drops, "world_losses": defeats[2], "pity_rewards": pity, "crafts": crafted - crafted_before, "fusions": fused - fused_before, "reforges": reforged - reforged_before,
		"discarded": drops - upgrades, "xp": xp, "xp_before": xp_before, "xp_after": experience, "best": best, "slot": best_slot,
		"before": average, "after": mean_power(gear), "materials": materials - materials_before,
		"rare_drops": rare_drops, "best_tier": best_tier, "materials_earned": materials_earned,
		"materials_spent": bank_before_auto - materials, "win_carry": offline_win_carry}

static func has_boss_breakdown(report: Dictionary) -> bool:
	return report.has("elite_wins") and report.has("elite_losses") and report.has("world_wins") and report.has("world_losses")

func merge_report(report: Dictionary) -> void:
	if pending.is_empty():
		# A short restart may advance fractional fight time or pay cooldown
		# without completing an encounter. Persist that state, but do not
		# interrupt training with an empty modal. Never discard an existing
		# unacknowledged report, including reports with zero victories.
		if Value.integer(report.get("wins", 0), 0) == 0 and Value.integer(report.get("losses", 0), 0) == 0 and Value.integer(report.get("drops", 0), 0) == 0 and Value.integer(report.get("crafts", 0), 0) == 0 and Value.integer(report.get("fusions", 0), 0) == 0 and Value.integer(report.get("reforges", 0), 0) == 0:
			return
		pending = report.duplicate(true)
		return
	# Partial flags are sticky: adding newer counts cannot reconstruct
	# missing legacy data in either of the combined reports.
	if not pending.has("materials_earned") or not pending.has("materials_spent") or not report.has("materials_earned") or not report.has("materials_spent") or Value.flag(report.get("materials_partial", false)):
		pending["materials_partial"] = true
	if not pending.has("losses") or not report.has("losses") or Value.flag(report.get("offline_sim_partial", false)):
		pending["offline_sim_partial"] = true
	if not has_boss_breakdown(pending) or not has_boss_breakdown(report) or Value.flag(report.get("boss_breakdown_partial", false)):
		pending["boss_breakdown_partial"] = true
	if not pending.has("penalty_seconds") or not report.has("penalty_seconds") or Value.flag(report.get("penalty_partial", false)):
		pending["penalty_partial"] = true
	for key: String in ["seconds", "wins", "losses", "penalty_seconds", "penalty_paid", "drops", "upgrades", "discarded", "materials", "rare_drops", "boss_drops", "elite_wins", "elite_losses", "world_wins", "world_losses", "pity_rewards", "crafts", "fusions", "reforges", "materials_earned", "materials_spent"]:
		var old_value := Value.integer(pending.get(key, 0), 0)
		var new_value := Value.integer(report.get(key, 0), 0)
		if key == "materials":
			pending[key] = clampi(old_value + clampi(new_value, -COUNTER_LIMIT, COUNTER_LIMIT), -COUNTER_LIMIT, COUNTER_LIMIT) if absf(float(old_value)) <= float(COUNTER_LIMIT) else old_value
		else:
			pending[key] = count_add(old_value, new_value)
	var xp := Value.number(report.get("xp", -1.0), -1.0)
	var old_xp := Value.number(pending.get("xp", -1.0), -1.0)
	if xp >= 0.0:
		pending["xp"] = xp if old_xp < 0.0 else log_add(old_xp, xp)
	var incoming_slot := Value.integer(report.get("slot", -1), -1)
	var incoming_power := Value.number(report.get("best", -1.0), -1.0)
	var incoming_tier := Value.integer(report.get("best_tier", 0), 0)
	if incoming_slot >= 0 and incoming_power >= 0.0 and better_report_drop(incoming_power, incoming_tier, Value.number(pending.get("best", -1.0), -1.0), Value.integer(pending.get("best_tier", 0), 0), Value.integer(pending.get("slot", -1), -1)):
		pending["best"] = incoming_power
		pending["slot"] = incoming_slot
		pending["best_tier"] = incoming_tier
	pending["after"] = report.get("after", pending.get("after", 0.0))
	# Old unacknowledged reports do not have an authentic starting XP value.
	if pending.has("xp_before") and report.has("xp_after"):
		pending["xp_after"] = report["xp_after"]
	pending["win_carry"] = report.get("win_carry", offline_win_carry)
	pending["penalty_remaining"] = report.get("penalty_remaining", offline_penalty_remaining)

func acknowledge() -> void:
	if save_error:
		return
	var previous := pending.duplicate(true)
	pending.clear()
	heartbeat(true)
	if save_error:
		pending = previous

func heartbeat(force: bool = false) -> void:
	if path.is_empty() or save_error:
		return
	var now_tick := Time.get_ticks_msec()
	if not force and now_tick - last_heartbeat < HEARTBEAT_MS:
		return
	last_heartbeat = now_tick
	last_seen = maxi(last_seen, int(Time.get_unix_time_from_system()))
	if not save():
		save_error = true

func _snapshot() -> Dictionary:
	return {"version": 2, "automation": {"fused": fused, "auto_crafted": auto_crafted,
		"recent_win_rate": recent_win_rate, "offline_boss_wins": offline_boss_wins, "offline_elite_wins": offline_elite_wins, "offline_world_wins": offline_world_wins, "offline_pity_rewards": offline_pity_rewards,
		"boss_matches": boss_matches, "boss_win_rate": boss_win_rate, "offline_win_carry": offline_win_carry, "offline_carry_duration": offline_carry_duration, "offline_penalty_remaining": offline_penalty_remaining, "offline_dry_wins": offline_dry_wins, "offline_pity_latched": offline_pity_latched,
		"income_ema": income_ema, "economy_samples": economy_samples, "power_milestone": power_milestone, "offline_materials_earned": offline_materials_earned,
		"dry_matches": dry_matches, "live_pity_rewards": live_pity_rewards, "reforged": reforged,
		"budget_spends": budget_spends, "loss_streak": loss_streak, "drought_materials": drought_materials,
		"combat_samples": combat_samples, "survival_ema": survival_ema, "enemy_remaining_ema": enemy_remaining_ema,
		"spend_ema": spend_ema, "spending_samples": spending_samples}, "rarities": Array(gear_rarity), "bonuses": Array(gear_bonus), "sets": Array(gear_set),
		"materials": materials, "crafted": crafted, "boss_wins": boss_wins, "dry_wins": dry_wins,
		"history": history.duplicate(), "rarity_drops": Array(rarity_drops), "gear": Array(gear), "affixes": Array(gear_affix), "priority": priority, "experience": experience, "live_matches": live_matches,
		"live_wins": live_wins, "match_seconds": match_seconds, "equipped": equipped, "discarded": discarded,
		"stolen": stolen, "last_seen": last_seen, "pending": pending.duplicate(true)}

static func _exact_integer(value: Variant, fallback: int) -> int:
	if value is float:
		var number: float = value
		if not is_finite(number) or floorf(number) != number:
			return fallback
	return Value.integer(value, fallback)

func _restore(data: Dictionary) -> bool:
	var version := _exact_integer(data.get("version", 0), 0)
	if version != 1 and version != 2:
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
	# Reject corrupt report fields before mutating any restored state.
	var restored_report := report as Dictionary
	for key: String in ["seconds", "wins", "losses", "penalty_seconds", "penalty_paid", "drops", "upgrades", "discarded", "rare_drops", "boss_drops", "elite_wins", "elite_losses", "world_wins", "world_losses", "pity_rewards", "crafts", "fusions", "reforges", "materials_earned", "materials_spent"]:
		if restored_report.has(key) and _exact_integer(restored_report[key], -1) < 0:
			return false
	for key: String in ["xp", "xp_before", "xp_after", "best", "before", "after"]:
		if restored_report.has(key) and not is_finite(Value.number(restored_report[key], NAN)):
			return false
	if restored_report.has("win_carry"):
		var report_carry := Value.number(restored_report["win_carry"], NAN)
		if not is_finite(report_carry) or report_carry < 0.0 or report_carry >= 1.0:
			return false
	var report_penalty := _exact_integer(restored_report.get("penalty_remaining", 0), -1)
	if report_penalty < 0 or report_penalty > OFFLINE_LOSS_PENALTY:
		return false
	var report_slot := _exact_integer(restored_report.get("slot", -1), -2)
	var report_tier := _exact_integer(restored_report.get("best_tier", 0), -1)
	if report_slot < -1 or report_slot >= SLOTS.size() or report_tier < 0 or report_tier >= RARITIES.size():
		return false
	for key: String in ["live_matches", "live_wins", "equipped", "discarded", "stolen", "last_seen"]:
		if _exact_integer(data.get(key, 0), -1) < 0:
			return false
	if _exact_integer(data.get("live_wins", 0), 0) > _exact_integer(data.get("live_matches", 0), 0):
		return false
	var affinities: Variant = data.get("affixes", Array(gear_affix))
	if not affinities is Array:
		return false
	var kinds := affinities as Array
	if kinds.size() != SLOTS.size():
		return false
	var restored_affixes := PackedInt32Array()
	for item: Variant in kinds:
		var kind := _exact_integer(item, -1)
		if kind < 0 or kind >= AFFINITIES.size():
			return false
		restored_affixes.append(kind)
	# Validate all new fields before changing any live equipment or counters.
	var tiers := PackedInt32Array()
	var masks := PackedInt32Array()
	var sets := PackedInt32Array()
	var drop_counts := PackedInt64Array()
	var restored_history: Array[String] = []
	tiers.resize(SLOTS.size())
	masks.resize(SLOTS.size())
	sets.resize(SLOTS.size())
	sets.fill(-1)
	drop_counts.resize(RARITIES.size())
	var restored_materials := 0
	var restored_crafted := 0
	var restored_boss_wins := 0
	var restored_dry := 0
	if version == 2:
		var raw_tiers: Variant = data.get("rarities")
		var raw_masks: Variant = data.get("bonuses")
		var raw_sets: Variant = data.get("sets")
		var raw_counts: Variant = data.get("rarity_drops")
		var raw_history: Variant = data.get("history")
		if not raw_tiers is Array or not raw_masks is Array or not raw_sets is Array or not raw_counts is Array or not raw_history is Array:
			return false
		var tier_items := raw_tiers as Array
		var mask_items := raw_masks as Array
		var set_items := raw_sets as Array
		var count_items := raw_counts as Array
		var history_items := raw_history as Array
		if tier_items.size() != SLOTS.size() or mask_items.size() != SLOTS.size() or set_items.size() != SLOTS.size() or count_items.size() != RARITIES.size() or history_items.size() > HISTORY_LIMIT:
			return false
		for i in SLOTS.size():
			var tier := _exact_integer(tier_items[i], -1)
			var mask := _exact_integer(mask_items[i], -1)
			var set_id := _exact_integer(set_items[i], -2)
			if tier < 0 or tier >= RARITIES.size() or mask < 0 or mask >= (1 << affix_pool_size(tier)) or set_id < -1 or set_id >= SETS.size():
				return false
			tiers[i] = tier
			masks[i] = mask
			sets[i] = set_id
		for i in RARITIES.size():
			var count := _exact_integer(count_items[i], -1)
			if count < 0:
				return false
			drop_counts[i] = count
		for entry: Variant in history_items:
			if not entry is String:
				return false
			var message := str(entry)
			if message.length() > 80:
				return false
			restored_history.append(message)
		restored_materials = _exact_integer(data.get("materials"), -1)
		restored_crafted = _exact_integer(data.get("crafted"), -1)
		restored_boss_wins = _exact_integer(data.get("boss_wins"), -1)
		restored_dry = _exact_integer(data.get("dry_wins"), -1)
		if restored_materials < 0 or restored_materials > MATERIAL_LIMIT or restored_crafted < 0 or restored_boss_wins < 0 or restored_dry < 0:
			return false
	var auto_data: Variant = data.get("automation", {}) if version == 2 else {}
	if not auto_data is Dictionary:
		return false
	var auto := auto_data as Dictionary
	var restored_fused := _exact_integer(auto.get("fused", 0), -1)
	var restored_auto_crafts := _exact_integer(auto.get("auto_crafted", 0), -1)
	var restored_rate := Value.number(auto.get("recent_win_rate", 0.5), NAN)
	var restored_offline_boss := _exact_integer(auto.get("offline_boss_wins", 0), -1)
	var restored_offline_pity := _exact_integer(auto.get("offline_pity_rewards", 0), -1)
	var restored_elite := _exact_integer(auto.get("offline_elite_wins", 0), -1)
	var restored_world := _exact_integer(auto.get("offline_world_wins", 0), -1)
	if restored_elite < 0 or restored_world < 0 or restored_elite > restored_offline_boss or restored_world > restored_offline_boss - restored_elite:
		return false
	if restored_fused < 0 or restored_auto_crafts < 0 or restored_auto_crafts > restored_crafted or not is_finite(restored_rate) or restored_rate < 0.0 or restored_rate > 1.0 or restored_offline_boss < 0 or restored_offline_pity < 0:
		return false
	var restored_boss_matches := _exact_integer(auto.get("boss_matches", 0), -1)
	var restored_boss_rate := Value.number(auto.get("boss_win_rate", 0.5), NAN)
	var restored_carry := Value.number(auto.get("offline_win_carry", 0.0), NAN)
	var restored_penalty := _exact_integer(auto.get("offline_penalty_remaining", 0), -1)
	if restored_penalty < 0 or restored_penalty > OFFLINE_LOSS_PENALTY:
		return false
	var restored_offline_dry := _exact_integer(auto.get("offline_dry_wins", 0), -1)
	var restored_pity_latch: Variant = auto.get("offline_pity_latched", false)
	if not restored_pity_latch is bool or (Value.flag(restored_pity_latch) and restored_offline_dry < OFFLINE_PITY_WINS - 50):
		return false
	if restored_boss_matches < 0 or restored_offline_dry < 0 or not is_finite(restored_boss_rate) or restored_boss_rate < 0.0 or restored_boss_rate > 1.0 or not is_finite(restored_carry) or restored_carry < 0.0 or restored_carry >= 1.0:
		return false
	# Older documents contain the fraction but not its original duration.
	# Interpret that fraction using their saved match duration.
	var legacy_duration := offline_fight_duration(duration) if restored_carry > 0.0 else 0
	var restored_carry_duration := _exact_integer(auto.get("offline_carry_duration", legacy_duration), -1)
	if restored_carry_duration != 0 and (restored_carry_duration < OFFLINE_MIN_FIGHT_SECONDS or restored_carry_duration > offline_fight_duration(1800.0)):
		return false
	if restored_carry_duration < 0 or (restored_carry > 0.0 and restored_carry_duration == 0) or (restored_carry == 0.0 and restored_carry_duration != 0):
		return false
	var restored_income := Value.number(auto.get("income_ema", ECONOMY_TARGET), NAN)
	var restored_samples := _exact_integer(auto.get("economy_samples", 0), -1)
	var restored_milestone := Value.number(auto.get("power_milestone", maxf(0.0, floorf(mean_power(values)))), NAN)
	var restored_offline_materials := _exact_integer(auto.get("offline_materials_earned", 0), -1)
	if not is_finite(restored_income) or restored_income < 0.0 or restored_income > 20.0 or restored_samples < 0 or not is_finite(restored_milestone) or restored_milestone < 0.0 or restored_offline_materials < 0:
		return false
	var restored_dry_matches := _exact_integer(auto.get("dry_matches", restored_dry), -1)
	var restored_live_pity := _exact_integer(auto.get("live_pity_rewards", 0), -1)
	var restored_reforged := _exact_integer(auto.get("reforged", 0), -1)
	if restored_dry_matches < 0 or restored_live_pity < 0 or restored_reforged < 0:
		return false
	var restored_budget := _exact_integer(auto.get("budget_spends", 0), -1)
	var restored_losses := _exact_integer(auto.get("loss_streak", 0), -1)
	var restored_relief := _exact_integer(auto.get("drought_materials", 0), -1)
	if restored_budget < 0 or restored_budget > 2 or restored_losses < 0 or restored_relief < 0:
		return false
	var restored_combat_samples := _exact_integer(auto.get("combat_samples", 0), -1)
	var restored_survival := Value.number(auto.get("survival_ema", 0.5), NAN)
	var restored_enemy_remaining := Value.number(auto.get("enemy_remaining_ema", 0.5), NAN)
	if restored_combat_samples < 0 or not is_finite(restored_survival) or restored_survival < 0.0 or restored_survival > 1.0 or not is_finite(restored_enemy_remaining) or restored_enemy_remaining < 0.0 or restored_enemy_remaining > 1.0:
		return false
	var restored_spend := Value.number(auto.get("spend_ema", 0.0), NAN)
	var restored_spending_samples := _exact_integer(auto.get("spending_samples", 0), -1)
	if not is_finite(restored_spend) or restored_spend < 0.0 or restored_spend > 20.0 or restored_spending_samples < 0:
		return false
	spend_ema = restored_spend
	spending_samples = restored_spending_samples
	combat_samples = restored_combat_samples
	survival_ema = restored_survival
	enemy_remaining_ema = restored_enemy_remaining
	budget_spends = restored_budget
	loss_streak = restored_losses
	drought_materials = restored_relief
	dry_matches = restored_dry_matches
	live_pity_rewards = restored_live_pity
	reforged = restored_reforged
	income_ema = restored_income
	economy_samples = restored_samples
	power_milestone = restored_milestone
	offline_materials_earned = restored_offline_materials
	boss_matches = restored_boss_matches
	boss_win_rate = restored_boss_rate
	offline_win_carry = restored_carry
	offline_carry_duration = restored_carry_duration
	offline_penalty_remaining = restored_penalty
	offline_dry_wins = restored_offline_dry
	offline_pity_latched = Value.flag(restored_pity_latch)
	fused = restored_fused
	auto_crafted = restored_auto_crafts
	recent_win_rate = restored_rate
	offline_boss_wins = restored_offline_boss
	offline_elite_wins = restored_elite
	offline_world_wins = restored_world
	offline_pity_rewards = restored_offline_pity
	gear = values
	gear_affix = restored_affixes
	gear_rarity = tiers
	gear_bonus = masks
	gear_set = sets
	rarity_drops = drop_counts
	history = restored_history
	materials = restored_materials
	crafted = restored_crafted
	boss_wins = restored_boss_wins
	dry_wins = restored_dry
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
	if path.is_empty() or save_error:
		return false
	# Keep a verified temporary document if rename fails, for next-launch recovery.
	# This only writes the loot file, never the neural checkpoint or shared SaveStore.
	var temporary := path + ".tmp"
	var contents := JSON.stringify(_snapshot(), "", true, true)
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return false
	var stored := file.store_string(contents)
	file.close()
	if not stored or FileAccess.get_file_as_string(temporary) != contents:
		return false
	if DirAccess.rename_absolute(temporary, path) != OK:
		Log.warning("NEAT loot: save rename failed; verified temporary file retained")
		return false
	return true
