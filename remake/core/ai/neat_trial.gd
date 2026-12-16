extends RefCounted
## Bounded, deterministic trial summaries.
const Value = preload("res://core/ai/neat_value.gd")
const MATCHES := 3
const ACTIONS := 30
const STYLE_FEATURES := 8
const DESCRIPTOR_SIZE := ACTIONS + STYLE_FEATURES
const MAX_COMBO_LENGTH := 5
const OBJECTIVES := 3
const NOVELTY_LIMIT := 32
const COMBO_LIMIT := 4
const ROSTER_SIZE := 21

## All ordered non-mirror VS pairs occur once per 140 generations.
static func benchmark_pair(seed_value: int, generation: int, trial_index: int) -> Vector2i:
	var index := generation * MATCHES + trial_index
	var own := posmod(posmod(seed_value, ROSTER_SIZE) + index, ROSTER_SIZE)
	var offset := 1 + posmod(floori(float(index) / float(ROSTER_SIZE)), ROSTER_SIZE - 1)
	return Vector2i(own, (own + offset) % ROSTER_SIZE)

static func vector_valid(v: Variant, size: int) -> bool:
	if not v is PackedFloat32Array:
		return false
	var a: PackedFloat32Array = v
	if a.size() != size:
		return false
	for x in a:
		if not is_finite(x) or x < 0.0 or x > 1.001:
			return false
	return true

static func descriptor_valid(raw: Variant) -> bool:
	return vector_valid(raw, ACTIONS) or vector_valid(raw, DESCRIPTOR_SIZE)

static func combo_valid(raw: Variant) -> bool:
	if not raw is Dictionary:
		return false
	var c: Dictionary = raw
	if not c.get("actions") is PackedInt32Array:
		return false
	var a: PackedInt32Array = c["actions"]
	var damage := Value.number(c.get("damage"), NAN)
	if a.size() < 2 or a.size() > MAX_COMBO_LENGTH or not is_finite(damage) or damage <= 0.0 or damage > 2.0:
		return false
	if c.has("samples") and (not c["samples"] is int or Value.integer(c["samples"]) < 1 or Value.integer(c["samples"]) > 32):
		return false
	if c.has("mean_damage"):
		var mean := Value.number(c["mean_damage"], NAN)
		if not is_finite(mean) or mean <= 0.0 or mean > damage:
			return false
	for action: int in a:
		if action < 0 or action >= ACTIONS:
			return false
	return true

static func bank_valid(raw: Variant) -> bool:
	if not raw is Dictionary:
		return false
	var bank: Dictionary = raw
	if bank.size() > 64:
		return false
	for character: Variant in bank:
		if not character is int or Value.integer(character) < 0 or Value.integer(character) >= 64 or not bank[character] is Array:
			return false
		var combos: Array = bank[character]
		if combos.size() > COMBO_LIMIT:
			return false
		for c: Variant in combos:
			if not combo_valid(c):
				return false
	return true

static func report_valid(raw: Variant) -> bool:
	if not raw is Dictionary:
		return false
	var r: Dictionary = raw
	if not is_finite(Value.number(r.get("score"), NAN)):
		return false
	for key: String in ["character", "group", "level"]:
		if not r.get(key) is int:
			return false
	if Value.integer(r["character"]) < 0 or Value.integer(r["character"]) >= 64 or Value.integer(r["group"]) < 0 or Value.integer(r["group"]) > 2 or Value.integer(r["level"]) < 0 or Value.integer(r["level"]) > 9:
		return false
	if not descriptor_valid(r.get("descriptor")) or not vector_valid(r.get("objectives"), OBJECTIVES):
		return false
	if r.has("opponent") and (not r["opponent"] is int or Value.integer(r["opponent"]) < 0 or Value.integer(r["opponent"]) >= 64):
		return false
	if r.has("peer") and not r["peer"] is bool:
		return false
	if r.has("peer_style") and (not Value.flag(r.get("peer", false)) or not r["peer_style"] is int or Value.integer(r["peer_style"]) < 0 or Value.integer(r["peer_style"]) >= 64):
		return false
	if r.has("peer_elo"):
		var peer_elo := Value.number(r["peer_elo"], NAN)
		if not Value.flag(r.get("peer", false)) or not is_finite(peer_elo) or peer_elo < 100.0 or peer_elo > 3000.0:
			return false
	if r.has("outcome"):
		var outcome := Value.number(r["outcome"], NAN)
		if not is_finite(outcome) or outcome < 0.0 or outcome > 1.0:
			return false
	return bank_valid({r["character"]: r.get("combos")})

static func stats_valid(raw: Variant) -> bool:
	if not raw is Dictionary:
		return false
	var stats: Dictionary = raw
	for key: Variant in stats:
		if not key is int or Value.integer(key) < 0 or Value.integer(key) >= 30 or not stats[key] is Array:
			return false
		var entry: Array = stats[key]
		if entry.size() != 2 or not entry[0] is int or Value.integer(entry[0]) < 1 or Value.integer(entry[0]) > 200 or not is_finite(Value.number(entry[1], NAN)):
			return false
	return true

static func observe(stats: Dictionary, report: Dictionary) -> void:
	var key := Value.integer(report["group"]) * 10 + Value.integer(report["level"])
	var entry: Array = stats.get(key, [0, 0.0])
	var count := mini(200, Value.integer(entry[0]) + 1)
	stats[key] = [count, lerpf(Value.number(entry[1]), Value.number(report["score"]), 1.0 / float(count))]

## Freeze reference statistics for a generation; sparse buckets use a small handicap.
static func correction(reference: Dictionary, group: int, level: int) -> float:
	var prior := float(group - 1) * 6.0 + float(level) * 2.0
	var key := group * 10 + level
	if not reference.has(key):
		return prior
	var total := 0.0
	var count := 0
	for e: Array in reference.values():
		total += Value.number(e[1]) * float(Value.integer(e[0]))
		count += Value.integer(e[0])
	var bucket: Array = reference[key]
	var n := Value.integer(bucket[0])
	var empirical := total / float(maxi(1, count)) - Value.number(bucket[1])
	return clampf(lerpf(prior, empirical, float(n) / float(n + 12)), -35.0, 35.0)

## Use only frozen matchup history, shrunk toward even odds. Sparse or
## absent observations contribute no large correction.
static func matchup_correction(reference: Dictionary, own: int, enemy: int) -> float:
	if own < 0 or enemy < 0 or own >= ROSTER_SIZE or enemy >= ROSTER_SIZE:
		return 0.0
	var entry: Array = reference.get(own * ROSTER_SIZE + enemy, [0, 0.5])
	var count := Value.integer(entry[0])
	var estimate := (Value.number(entry[1]) * float(count) + 6.0) / float(count + 12)
	return clampf((0.5 - estimate) * 24.0, -12.0, 12.0)

static func peer_correction(elo: float) -> float:
	return clampf((elo - 1000.0) * 0.025, -15.0, 15.0)

static func distance(a: PackedFloat32Array, b: PackedFloat32Array) -> float:
	var total := 0.0
	for i in ACTIONS:
		total += absf(a[i] - b[i])
	var actions := clampf(total * 0.5, 0.0, 1.0)
	if a.size() != DESCRIPTOR_SIZE or b.size() != DESCRIPTOR_SIZE:
		return actions
	var style := 0.0
	for i in range(ACTIONS, DESCRIPTOR_SIZE):
		style += absf(a[i] - b[i])
	return 0.55 * actions + 0.45 * style / float(STYLE_FEATURES)

static func novelty(descriptor: PackedFloat32Array, history: Array) -> float:
	if history.is_empty():
		return 0.0
	var distances: Array[float] = []
	for other: PackedFloat32Array in history:
		distances.append(distance(descriptor, other))
	distances.sort()
	var n := mini(5, distances.size())
	var total := 0.0
	for i in n:
		total += distances[i]
	return total / float(n)

## Retain the historical peak and a bounded mean of confirmed observations.
## Counts represent observed evidence, not a measured success probability.
static func combo_quality(combo: Dictionary) -> float:
	var peak := Value.number(combo["damage"])
	var mean := Value.number(combo.get("mean_damage", peak))
	var count := Value.integer(combo.get("samples", 1))
	return (0.35 * peak + 0.65 * mean) * lerpf(0.85, 1.0, minf(1.0, float(count) / 4.0))

static func remember_combo(bank: Array, candidate: Dictionary) -> void:
	if not combo_valid(candidate):
		return
	for i in bank.size():
		var existing: Dictionary = bank[i]
		if existing["actions"] == candidate["actions"]:
			var merged := existing.duplicate(true)
			var old_peak := Value.number(existing["damage"])
			var new_peak := Value.number(candidate["damage"])
			var old_count := Value.integer(existing.get("samples", 1))
			var new_count := Value.integer(candidate.get("samples", 1))
			var alpha := float(new_count) / float(old_count + new_count)
			merged["damage"] = maxf(old_peak, new_peak)
			merged["mean_damage"] = minf(Value.number(merged["damage"]), lerpf(Value.number(existing.get("mean_damage", old_peak)), Value.number(candidate.get("mean_damage", new_peak)), alpha))
			merged["samples"] = mini(32, old_count + new_count)
			bank[i] = merged
			bank.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return combo_quality(a) > combo_quality(b))
			return
	bank.append(candidate.duplicate(true))
	bank.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return combo_quality(a) > combo_quality(b))
	if bank.size() > COMBO_LIMIT:
		bank.pop_back()

## Matchup outcome history is bounded, and only the frozen copy schedules trials.
static func matchups_valid(raw: Variant, limit: int = ROSTER_SIZE * ROSTER_SIZE) -> bool:
	if not raw is Dictionary:
		return false
	var data: Dictionary = raw
	if data.size() > limit:
		return false
	for key: Variant in data:
		if not key is int or Value.integer(key) < 0 or Value.integer(key) >= limit or not data[key] is Array:
			return false
		var entry: Array = data[key]
		if entry.size() != 2 or not entry[0] is int or Value.integer(entry[0]) < 1 or Value.integer(entry[0]) > 200:
			return false
		var rate := Value.number(entry[1], NAN)
		if not is_finite(rate) or rate < 0.0 or rate > 1.0:
			return false
	return true

static func dominates(a: PackedFloat32Array, b: PackedFloat32Array) -> bool:
	if a.size() != b.size() or a.is_empty():
		return false
	var strict := false
	for i in a.size():
		if a[i] < b[i]:
			return false
		if a[i] > b[i]:
			strict = true
	return strict

## Exact nondominated sorting. Old partially evaluated generations may lack
## metrics; fall back to scalar selection until all comparable reports exist.
static func pareto_fronts(genomes: Array[Dictionary]) -> PackedInt32Array:
	var result := PackedInt32Array()
	result.resize(genomes.size())
	# Narrow each validated Dictionary value once before typed comparisons.
	var metrics: Array[PackedFloat32Array] = []
	for genome in genomes:
		var raw: Variant = genome.get("selection_metrics")
		if not vector_valid(raw, 6):
			return result
		metrics.append(raw as PackedFloat32Array)
	# Compare each pair once; peel fronts using domination counts.
	var counts := PackedInt32Array()
	counts.resize(metrics.size())
	var outgoing: Array[PackedInt32Array] = []
	for i in metrics.size():
		outgoing.append(PackedInt32Array())
	for i in metrics.size():
		for j in range(i + 1, metrics.size()):
			if dominates(metrics[i], metrics[j]):
				var targets: PackedInt32Array = outgoing[i]
				targets.append(j)
				outgoing[i] = targets
				counts[j] += 1
			elif dominates(metrics[j], metrics[i]):
				var targets: PackedInt32Array = outgoing[j]
				targets.append(i)
				outgoing[j] = targets
				counts[i] += 1
	var front: Array[int] = []
	for i in metrics.size():
		if counts[i] == 0:
			front.append(i)
	var rank := 0
	while not front.is_empty():
		var next: Array[int] = []
		for i in front:
			result[i] = rank
			var targets: PackedInt32Array = outgoing[i]
			for j in targets:
				counts[j] -= 1
				if counts[j] == 0:
					next.append(j)
		front = next
		rank += 1
	return result
