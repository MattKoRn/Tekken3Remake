extends RefCounted
## Online logistic matchup head. Sparse one-hot inputs represent the candidate,
## opponent pair, difficulty band and candidate/difficulty interaction.
## This augments the single shared combat brain; it never edits combat genes.
const Value = preload("res://core/ai/neat_value.gd")
const FIGHTERS := 64
const PAIRS := FIGHTERS * FIGHTERS
const BANDS := 3
const WIDTH := 1 + FIGHTERS + PAIRS + BANDS + FIGHTERS * BANDS
const EXPLORATION := 0.12
const UNCERTAINTY := 0.08
var weights := PackedFloat32Array()
var counts: Dictionary = {}
var completed := 0

func _init() -> void:
	weights.resize(WIDTH)

static func _valid_fighter(id: int) -> bool:
	return id >= 0 and id < FIGHTERS

static func _pair(own: int, enemy: int) -> int:
	return own * FIGHTERS + enemy

static func _band(difficulty: float) -> int:
	return clampi(floori(clampf(difficulty, 0.0, 1.0) * float(BANDS)), 0, BANDS - 1)

static func _indices(own: int, enemy: int, difficulty: float) -> PackedInt32Array:
	var band := _band(difficulty)
	return PackedInt32Array([0, 1 + own, 1 + FIGHTERS + _pair(own, enemy),
		1 + FIGHTERS + PAIRS + band, 1 + FIGHTERS + PAIRS + BANDS + own * BANDS + band])

## Historical revision-7 matchup outcomes are weak priors, not fresh arcade
## observations. Their influence fades as the online head learns.
func predict(own: int, enemy: int, difficulty: float, history: Dictionary = {}) -> float:
	if not _valid_fighter(own) or not _valid_fighter(enemy):
		return 0.5
	var logit := 0.0
	for index in _indices(own, enemy, difficulty):
		logit += weights[index]
	var learned := 1.0 / (1.0 + exp(-clampf(logit, -12.0, 12.0)))
	if own < 21 and enemy < 21 and history.has(own * 21 + enemy):
		var prior: Array = history[own * 21 + enemy]
		var n := Value.number(prior[0])
		var rate := (n * Value.number(prior[1]) + 3.0) / (n + 6.0)
		var mix := minf(0.35, n / (n + 20.0)) / (1.0 + 0.2 * float(experience(own, enemy, difficulty)))
		learned = lerpf(learned, rate, mix)
	return learned

func experience(own: int, enemy: int, difficulty: float) -> int:
	return Value.integer(counts.get(_pair(own, enemy) * BANDS + _band(difficulty), 0))

## Constant nonzero learning rate, bounded weights and decaying effective count:
## the head can reverse a previously learned preference as the combat brain evolves.
func observe(own: int, enemy: int, difficulty: float, outcome: float) -> void:
	if not _valid_fighter(own) or not _valid_fighter(enemy) or not is_finite(difficulty) or not is_finite(outcome):
		return
	var error := clampf(outcome, 0.0, 1.0) - predict(own, enemy, difficulty)
	var indices := _indices(own, enemy, difficulty)
	var rates := PackedFloat32Array([0.025, 0.10, 0.30, 0.05, 0.12])
	for i in indices.size():
		var index := indices[i]
		weights[index] = clampf(weights[index] * 0.999 + rates[i] * error, -4.0, 4.0)
	var key := _pair(own, enemy) * BANDS + _band(difficulty)
	counts[key] = mini(200, Value.integer(counts.get(key, 0)) + 1)
	if completed < 9223372036854775807:
		completed += 1

## 80% exploitation, 12% uniform exploration, 8% uncertainty-directed exploration.
## No previous-fighter exclusion: the current best fighter can be retained.
func choose(candidates: PackedInt32Array, enemy: int, difficulty: float, random: RandomNumberGenerator, history: Dictionary = {}) -> int:
	var valid := PackedInt32Array()
	for own in candidates:
		if _valid_fighter(own) and not valid.has(own):
			valid.append(own)
	if valid.is_empty():
		return -1
	var roll := random.randf()
	if roll < EXPLORATION or not _valid_fighter(enemy):
		return valid[random.randi_range(0, valid.size() - 1)]
	var explore := roll < EXPLORATION + UNCERTAINTY
	var best := -INF
	var tied := PackedInt32Array()
	for own in valid:
		var score := predict(own, enemy, difficulty, history)
		if explore:
			score += 0.65 / sqrt(1.0 + float(experience(own, enemy, difficulty)))
		if score > best + 0.000001:
			best = score
			tied = PackedInt32Array([own])
		elif absf(score - best) <= 0.000001:
			tied.append(own)
	return tied[random.randi_range(0, tied.size() - 1)]

func snapshot() -> Dictionary:
	return {"weights": weights.duplicate(), "counts": counts.duplicate(true), "completed": completed}

func restore(data: Variant) -> bool:
	if not data is Dictionary:
		return false
	var saved: Dictionary = data
	if not saved.get("weights") is PackedFloat32Array or not saved.get("counts") is Dictionary or not saved.get("completed") is int:
		return false
	var w: PackedFloat32Array = saved["weights"]
	var c: Dictionary = saved["counts"]
	var n := Value.integer(saved["completed"], -1)
	if w.size() != WIDTH or c.size() > PAIRS * BANDS or n < 0:
		return false
	for weight in w:
		if not is_finite(weight) or absf(weight) > 4.0:
			return false
	for key: Variant in c:
		if not key is int or key < 0 or key >= PAIRS * BANDS or not c[key] is int or c[key] < 1 or c[key] > 200:
			return false
	weights = w.duplicate()
	counts = c.duplicate(true)
	completed = n
	return true
