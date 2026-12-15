extends RefCounted
## Recurrent NEAT: historical edge/split markings, topology mutation, compatibility
## species, fitness sharing, crossover and champion preservation. No game-state dependency.

const Value = preload("res://core/ai/neat_value.gd")
const INPUTS := 32
const OUTPUTS := 31
const FIRST_HIDDEN := INPUTS + OUTPUTS
const SIZE := 24
const MAX_EDGES := 384
const MIN_SIZE := 24
const MAX_SIZE := 64
const THRESHOLD := 1.4
const SCHEMA := 2

var rng := RandomNumberGenerator.new()
var generation := 0
var threshold := THRESHOLD
var mutation_scale := 1.0
var stagnation := 0
var generation_best := -1.0e20
var species_count := 0
var cursor := 0
var population: Array[Dictionary] = []
var champion: Dictionary = {}
var champion_score := -1.0e20
var marks: Dictionary = {}
var splits: Dictionary = {}
var ranks: Dictionary = {}
var next_node := FIRST_HIDDEN
var next_mark := 0

func _init(seed_value: int = 1) -> void:
	rng.seed = seed_value
	for n in FIRST_HIDDEN:
		ranks[n] = 0.0 if n < INPUTS else 1.0
	for i in SIZE:
		var edges: Dictionary = {}
		for a in INPUTS:
			for b in range(INPUTS, FIRST_HIDDEN):
				if rng.randf() < 0.10 or a == 8:
					edges[_mark(a, b)] = [a, b, rng.randf_range(-1.0, 1.0), true]
		# Delayed output feedback provides an initial memory path.
		var output := rng.randi_range(INPUTS, FIRST_HIDDEN - 1)
		edges[_mark(output, output)] = [output, output, rng.randf_range(-0.5, 0.5), true]
		population.append({"edges": edges, "score": 0.0})

func _mark(a: int, b: int) -> int:
	var key := "%d:%d" % [a, b]
	if not marks.has(key):
		marks[key] = next_mark
		next_mark += 1
	return Value.integer(marks[key])

func _nodes(edges: Dictionary) -> Array[int]:
	var nodes: Array[int] = []
	for n in FIRST_HIDDEN:
		nodes.append(n)
	for item: Array in edges.values():
		for n: int in [Value.integer(item[0]), Value.integer(item[1])]:
			if not nodes.has(n):
				nodes.append(n)
	nodes.sort_custom(func(a: int, b: int) -> bool:
		var ra := Value.number(ranks[a])
		var rb := Value.number(ranks[b])
		return a < b if ra == rb else ra < rb)
	return nodes

## All forward edges use current activations; same/backward-rank edges use the
## previous decision's activations. Memory belongs to a match controller, not a genome.
func evaluate(genome: Dictionary, features: PackedFloat32Array, memory: Dictionary = {}) -> PackedFloat32Array:
	var result := PackedFloat32Array()
	result.resize(OUTPUTS)
	if features.size() != INPUTS:
		return result
	var edges: Dictionary = genome["edges"] as Dictionary
	var incoming: Dictionary = {}
	for e: Array in edges.values():
		if Value.flag(e[3]):
			var target := Value.integer(e[1])
			if not incoming.has(target):
				incoming[target] = []
			(incoming[target] as Array).append(e)
	var values: Dictionary = {}
	for n in INPUTS:
		values[n] = features[n]
	for n in _nodes(edges):
		if n < INPUTS:
			continue
		var total := 0.0
		for e: Array in (incoming.get(n, []) as Array):
			var a := Value.integer(e[0])
			var activation := Value.number(values.get(a, 0.0)) if Value.number(ranks[a]) < Value.number(ranks[n]) else Value.number(memory.get(a, 0.0))
			total += activation * Value.number(e[2])
		values[n] = tanh(total)
	for n in OUTPUTS:
		result[n] = Value.number(values[INPUTS + n])
	memory.clear()
	memory.merge(values)
	return result

func _mutate(genome: Dictionary) -> void:
	var edges: Dictionary = genome["edges"] as Dictionary
	for e: Array in edges.values():
		if rng.randf() < minf(0.98, 0.85 * mutation_scale):
			e[2] = clampf(Value.number(e[2]) + rng.randfn(0.0, 0.35 * mutation_scale), -5.0, 5.0)
		if rng.randf() < 0.02 * mutation_scale:
			e[3] = not Value.flag(e[3])
	if edges.size() < MAX_EDGES and rng.randf() < minf(0.65, 0.25 * mutation_scale):
		var nodes := _nodes(edges)
		for attempt in 20:
			var a := nodes[rng.randi_range(0, nodes.size() - 1)]
			var b := nodes[rng.randi_range(0, nodes.size() - 1)]
			if b < INPUTS or (Value.number(ranks[a]) >= Value.number(ranks[b]) and rng.randf() >= 0.35):
				continue
			var mark := _mark(a, b)
			if not edges.has(mark):
				edges[mark] = [a, b, rng.randf_range(-1.0, 1.0), true]
				break
	if edges.size() + 2 > MAX_EDGES or rng.randf() >= minf(0.4, 0.12 * mutation_scale):
		return
	var enabled: Array[int] = []
	for mark: int in edges:
		var edge: Array = edges[mark] as Array
		if Value.flag(edge[3]) and Value.number(ranks[edge[0]]) < Value.number(ranks[edge[1]]):
			enabled.append(mark)
	if enabled.is_empty():
		return
	var old := enabled[rng.randi_range(0, enabled.size() - 1)]
	var e: Array = edges[old] as Array
	var a := Value.integer(e[0])
	var b := Value.integer(e[1])
	var rank := (Value.number(ranks[a]) + Value.number(ranks[b])) * 0.5
	if rank <= Value.number(ranks[a]) or rank >= Value.number(ranks[b]):
		return
	if not splits.has(old):
		splits[old] = next_node
		ranks[next_node] = rank
		next_node += 1
	var node := Value.integer(splits[old])
	e[3] = false
	edges[_mark(a, node)] = [a, node, 1.0, true]
	edges[_mark(node, b)] = [node, b, Value.number(e[2]), true]

func _distance(a: Dictionary, b: Dictionary) -> float:
	var ea: Dictionary = a["edges"] as Dictionary
	var eb: Dictionary = b["edges"] as Dictionary
	var shared := 0
	var delta := 0.0
	for mark: int in ea:
		if eb.has(mark):
			var x: Array = ea[mark] as Array
			var y: Array = eb[mark] as Array
			shared += 1
			delta += absf(Value.number(x[2]) - Value.number(y[2]))
	var unmatched := ea.size() + eb.size() - 2 * shared
	return 2.0 * Value.number(unmatched) / Value.number(maxi(1, maxi(ea.size(), eb.size()))) + 0.5 * delta / Value.number(maxi(1, shared))

func _cross(a: Dictionary, b: Dictionary) -> Dictionary:
	if Value.number(b["score"]) > Value.number(a["score"]):
		return _cross(b, a)
	var ea: Dictionary = a["edges"] as Dictionary
	var eb: Dictionary = b["edges"] as Dictionary
	var child: Dictionary = {}
	for mark: int in ea:
		var x: Array = ea[mark] as Array
		var selected := x
		if eb.has(mark):
			var y: Array = eb[mark] as Array
			if rng.randf() < 0.5:
				selected = y
			selected = selected.duplicate()
			if not Value.flag(x[3]) or not Value.flag(y[3]):
				selected[3] = rng.randf() >= 0.75
		child[mark] = selected.duplicate()
	return {"edges": child, "score": 0.0}

func current() -> Dictionary:
	return population[cursor]

func best() -> Dictionary:
	return current() if champion.is_empty() else champion

func record(score: float) -> void:
	if not is_finite(score):
		return
	var genome := current()
	genome["score"] = score
	if score > champion_score:
		champion_score = score
		champion = current().duplicate(true)
	cursor += 1
	if cursor == population.size():
		_evolve()

func _evolve() -> void:
	population.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return Value.number(a["score"]) > Value.number(b["score"]))
	var best_genome: Dictionary = population[0]
	var best_score := Value.number(best_genome["score"])
	var target_size := population.size()
	if best_score > generation_best + 0.5:
		generation_best = best_score
		stagnation = 0
		target_size = maxi(MIN_SIZE, target_size - 4)
	else:
		stagnation += 1
		if stagnation % 4 == 0:
			target_size = mini(MAX_SIZE, target_size + 8)
	mutation_scale = clampf(1.0 + Value.number(stagnation) * 0.15, 1.0, 2.5)
	var species: Array[Array] = []
	for genome in population:
		var assigned := false
		for group in species:
			if _distance(genome, group[0] as Dictionary) < threshold:
				group.append(genome)
				assigned = true
				break
		if not assigned:
			species.append([genome])
	species_count = species.size()
	# Higher compatibility threshold merges species; lower threshold separates them.
	if species_count > 8:
		threshold = minf(4.0, threshold + 0.12)
	elif species_count < 4:
		threshold = maxf(0.25, threshold - 0.12)
	var worst_genome: Dictionary = population[population.size() - 1]
	var floor_score := Value.number(worst_genome["score"])
	var weights := PackedFloat32Array()
	var total := 0.0
	for group in species:
		var weight := 0.0
		for member: Dictionary in group:
			weight += Value.number(member["score"]) - floor_score + 0.01
		weight /= Value.number(group.size())
		total += weight
		weights.append(total)
	var next: Array[Dictionary] = []
	var elite: Dictionary = population[0].duplicate(true)
	elite["score"] = 0.0
	next.append(elite)
	while next.size() < target_size:
		var draw := rng.randf() * total
		var index := 0
		while index < weights.size() - 1 and draw > weights[index]:
			index += 1
		var group := species[index]
		var pool := maxi(1, ceili(Value.number(group.size()) * 0.5))
		var a: Dictionary = group[rng.randi_range(0, pool - 1)] as Dictionary
		var b: Dictionary = group[rng.randi_range(0, pool - 1)] as Dictionary
		var child := _cross(a, b)
		_mutate(child)
		next.append(child)
	population = next
	cursor = 0
	generation += 1

func snapshot() -> Dictionary:
	return {"schema": SCHEMA, "threshold": threshold, "mutation_scale": mutation_scale,
		"stagnation": stagnation, "generation_best": generation_best, "species_count": species_count,
		"population": population, "champion": champion, "champion_score": champion_score,
		"generation": generation, "cursor": cursor, "marks": marks, "splits": splits,
		"ranks": ranks, "next_node": next_node, "next_mark": next_mark,
		"seed": rng.seed, "rng_state": rng.state}

## Checkpoint is local trusted data; reject unsupported shape before replacing state.
func restore(data: Dictionary) -> bool:
	if Value.integer(data.get("schema", -1), -1) != SCHEMA:
		return false
	for key: String in ["population", "champion", "champion_score", "generation", "cursor", "marks",
			"splits", "ranks", "next_node", "next_mark", "seed", "rng_state"]:
		if not data.has(key):
			return false
	if not data["population"] is Array or not data["champion"] is Dictionary:
		return false
	for key: String in ["marks", "splits", "ranks"]:
		if not data[key] is Dictionary:
			return false
	var saved: Array = data["population"] as Array
	var saved_cursor := Value.integer(data["cursor"], -1)
	if saved.size() < MIN_SIZE or saved.size() > MAX_SIZE or saved_cursor < 0 or saved_cursor >= saved.size():
		return false
	var saved_ranks: Dictionary = data["ranks"] as Dictionary
	for n in FIRST_HIDDEN:
		if not saved_ranks.has(n):
			return false
	for node: Variant in saved_ranks:
		if not node is int or not is_finite(Value.number(saved_ranks[node], NAN)):
			return false
	for key: String in ["generation", "next_node", "next_mark", "seed", "rng_state"]:
		if not data[key] is int:
			return false
	if not is_finite(Value.number(data["champion_score"], NAN)):
		return false
	var all_genomes := saved.duplicate()
	var saved_champion: Dictionary = data["champion"] as Dictionary
	if not saved_champion.is_empty():
		all_genomes.append(saved_champion)
	for item: Variant in all_genomes:
		if not item is Dictionary:
			return false
		var g: Dictionary = item as Dictionary
		if not g.get("edges") is Dictionary or not is_finite(Value.number(g.get("score"), NAN)):
			return false
		var edges: Dictionary = g["edges"] as Dictionary
		if edges.size() > MAX_EDGES:
			return false
		for raw: Variant in edges.values():
			if not raw is Array:
				return false
			var e: Array = raw as Array
			if e.size() != 4 or not saved_ranks.has(e[0]) or not saved_ranks.has(e[1]):
				return false
			if not e[0] is int or not e[1] is int or not e[3] is bool:
				return false
			if Value.integer(e[0], -1) < 0 or Value.integer(e[1], -1) < INPUTS or not is_finite(Value.number(e[2], NAN)):
				return false
	var saved_threshold := Value.number(data.get("threshold", THRESHOLD), NAN)
	var saved_scale := Value.number(data.get("mutation_scale", 1.0), NAN)
	var saved_best := Value.number(data.get("generation_best", -1.0e20), NAN)
	if not is_finite(saved_threshold) or not is_finite(saved_scale) or not is_finite(saved_best):
		return false
	threshold = clampf(saved_threshold, 0.25, 4.0)
	mutation_scale = clampf(saved_scale, 1.0, 2.5)
	generation_best = saved_best
	stagnation = maxi(0, Value.integer(data.get("stagnation", 0)))
	species_count = maxi(0, Value.integer(data.get("species_count", 0)))
	population.assign(saved)
	champion = saved_champion
	champion_score = Value.number(data["champion_score"])
	generation = Value.integer(data["generation"])
	cursor = saved_cursor
	marks = data["marks"] as Dictionary
	splits = data["splits"] as Dictionary
	ranks = saved_ranks
	next_node = Value.integer(data["next_node"])
	next_mark = Value.integer(data["next_mark"])
	rng.seed = Value.integer(data["seed"])
	rng.state = Value.integer(data["rng_state"])
	return true
