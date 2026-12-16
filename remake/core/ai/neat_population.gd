extends RefCounted
## Recurrent NEAT: historical edge/split markings, topology mutation, compatibility
## species, fitness sharing, crossover and champion preservation. No game-state dependency.

const Value = preload("res://core/ai/neat_value.gd")
const Trial = preload("res://core/ai/neat_trial.gd")
const INPUTS := 32
# Keep old output/hidden IDs stable: appended observations have reserved IDs.
const EXTRA_INPUT_BASE := 1000000
const LEGACY_EXTRA_INPUTS := 10
const LEGACY_FEATURE_COUNT := INPUTS + LEGACY_EXTRA_INPUTS
# A stable append-only feature ABI. Separate blocks for controlled fighter/enemy.
const CONTEXT_CHARACTER_COUNT := 23 # 22 IDs and unknown
const CONTEXT_BANK_COUNT := 22 # bank types 0..20 and unknown
const CONTEXT_SLOT_BITS := 16
const CONTEXT_ROW_BITS := 16
const CONTEXT_TRAITS := 12
const CONTEXT_PER_FIGHTER := CONTEXT_CHARACTER_COUNT + CONTEXT_BANK_COUNT + CONTEXT_SLOT_BITS + CONTEXT_ROW_BITS + CONTEXT_TRAITS
const CONTEXT_FEATURES := CONTEXT_PER_FIGHTER * 2
const CONTEXT_BASE := EXTRA_INPUT_BASE + LEGACY_EXTRA_INPUTS
const PREVIOUS_FEATURE_COUNT := INPUTS + LEGACY_EXTRA_INPUTS + CONTEXT_FEATURES
const OLD_HISTORY_INPUTS := 12
const HISTORY_INPUTS := 20
const REV4_FEATURE_COUNT := PREVIOUS_FEATURE_COUNT + OLD_HISTORY_INPUTS
const HISTORY_BASE := CONTEXT_BASE + CONTEXT_FEATURES
const PREDICTION_INPUTS := 12
const PREDICTION_BASE := HISTORY_BASE + HISTORY_INPUTS
const FEATURE_COUNT := INPUTS + LEGACY_EXTRA_INPUTS + CONTEXT_FEATURES + HISTORY_INPUTS
const EXTRA_INPUTS := FEATURE_COUNT - INPUTS + PREDICTION_INPUTS
const EXTENDED_FEATURE_COUNT := INPUTS + EXTRA_INPUTS
const ARCHIVE_LIMIT := 16
const CHARACTER_LIMIT := 64
const REVISION := 7
const MAP_LIMIT := 64
const ELO_INITIAL := 1000.0
const PLASTIC_LIMIT := 0.08
const MEMORY_LIMIT := 0.9
const OUTPUTS := 31
# Append-only locomotion head: gate, horizontal, duck, jump, quick-tap/sidestep.
const EXTRA_OUTPUT_BASE := 2000000
const EXTRA_OUTPUTS := 5
const FIRST_HIDDEN := INPUTS + OUTPUTS
const SIZE := 24
const BASE_EDGES := 384
const MAX_EDGES := 768
const MODULES := 5
const MIN_SIZE := 24
const MAX_SIZE := 64
const THRESHOLD := 1.4
const SCHEMA := 2

var rng := RandomNumberGenerator.new()
var generation := 0
var edge_budget := BASE_EDGES
var matchup_stats: Dictionary = {}
var matchup_reference: Dictionary = {}
var rival_stats: Dictionary = {}
var rival_reference: Dictionary = {}
var threshold := THRESHOLD
var mutation_scale := 1.0
var stagnation := 0
var generation_best := -1.0e20
var species_count := 0
var archive: Array[Dictionary] = []
var style_map: Dictionary = {}
var character_archive: Dictionary = {}
var recovery_count := 0
var pending_trials: Array[Dictionary] = []
var novelty_history: Array[PackedFloat32Array] = []
var combo_bank: Dictionary = {}
var difficulty_stats: Dictionary = {}
var difficulty_reference: Dictionary = {}
var curriculum := 0.15
var curriculum_sum := 0.0
var curriculum_count := 0
var cursor := 0
var population: Array[Dictionary] = []
var champion: Dictionary = {}
var champion_score := -1.0e20
var marks: Dictionary = {}
var splits: Dictionary = {}
var ranks: Dictionary = {}
var next_node := FIRST_HIDDEN
var next_mark := 0

func _init(seed_value: int = 1, seed_population: bool = true) -> void:
	rng.seed = seed_value
	for n in FIRST_HIDDEN:
		ranks[n] = 0.0 if n < INPUTS else 1.0
	for i in EXTRA_INPUTS:
		ranks[EXTRA_INPUT_BASE + i] = 0.0
	for i in EXTRA_OUTPUTS:
		ranks[EXTRA_OUTPUT_BASE + i] = 1.0
	if seed_population:
		for i in SIZE:
			population.append(_fresh_genome())

static func _input_node(n: int) -> bool:
	return n < INPUTS or (n >= EXTRA_INPUT_BASE and n < EXTRA_INPUT_BASE + EXTRA_INPUTS)

static func _output_node(n: int) -> bool:
	return (n >= INPUTS and n < FIRST_HIDDEN) or (n >= EXTRA_OUTPUT_BASE and n < EXTRA_OUTPUT_BASE + EXTRA_OUTPUTS)

static func _hidden_node(n: int) -> bool:
	return n >= FIRST_HIDDEN and not _input_node(n) and not _output_node(n)

func _fresh_genome() -> Dictionary:
	var edges: Dictionary = {}
	for a in LEGACY_FEATURE_COUNT:
		var source := a if a < INPUTS else EXTRA_INPUT_BASE + a - INPUTS
		for b in range(INPUTS, FIRST_HIDDEN):
			if rng.randf() < (0.10 if a < INPUTS else 0.06) or a == 8:
				edges[_mark(source, b)] = [source, b, rng.randf_range(-1.0, 1.0), true]
	# Delayed output-to-output and self feedback seed evolving temporal memory.
	for i in 4:
		var a := rng.randi_range(INPUTS, FIRST_HIDDEN - 1)
		var b := a if i == 0 else rng.randi_range(INPUTS, FIRST_HIDDEN - 1)
		edges[_mark(a, b)] = [a, b, rng.randf_range(-0.5, 0.5), true]
	var genome := {"edges": edges, "score": 0.0}
	_seed_movement(genome)
	_seed_context(genome)
	_seed_history(genome)
	_seed_prediction(genome)
	genome["reward_mix"] = 0.75
	for e: Array in edges.values():
		if e.size() == 4:
			e.append(rng.randf_range(-0.02, 0.02))
	return genome

## Seed one small outgoing link per context channel wherever capacity allows.
## Interleave sides so a nearly-full legacy genome gets both perspectives.
## The existing connections and innovation IDs are never replaced.
func _seed_context(genome: Dictionary) -> void:
	var edges: Dictionary = genome["edges"] as Dictionary
	for channel in CONTEXT_PER_FIGHTER:
		for side in 2:
			if edges.size() >= edge_budget:
				return
			var source := CONTEXT_BASE + side * CONTEXT_PER_FIGHTER + channel
			var target := rng.randi_range(INPUTS, FIRST_HIDDEN - 1)
			var mark := _mark(source, target)
			if not edges.has(mark):
				edges[mark] = [source, target, rng.randf_range(-0.10, 0.10), true]

## Append-only temporal observations; never replace inherited weights.
func _seed_history(genome: Dictionary) -> void:
	var edges: Dictionary = genome["edges"]
	for channel in HISTORY_INPUTS:
		if edges.size() >= edge_budget:
			return
		var source := HISTORY_BASE + channel
		var present := false
		for e: Array in edges.values():
			if Value.integer(e[0]) == source:
				present = true
				break
		if not present:
			var target := rng.randi_range(INPUTS, FIRST_HIDDEN - 1)
			var mark := _mark(source, target)
			if not edges.has(mark):
				edges[mark] = [source, target, rng.randf_range(-0.12, 0.12), true]

## Append-only prediction links, never replacing old weights.
func _seed_prediction(genome: Dictionary) -> void:
	var edges: Dictionary = genome["edges"]
	var seen: Dictionary = {}
	for e: Array in edges.values():
		seen[e[0]] = true
	for i in PREDICTION_INPUTS:
		if edges.size() >= edge_budget:
			break
		var source := PREDICTION_BASE + i
		if not seen.has(source):
			var target := rng.randi_range(INPUTS, FIRST_HIDDEN - 1)
			edges[_mark(source, target)] = [source, target, rng.randf_range(-0.12, 0.12), true, 0.0]

static func has_movement_edges(genome: Dictionary) -> bool:
	for e: Array in (genome["edges"] as Dictionary).values():
		var target := Value.integer(e[1])
		if target >= EXTRA_OUTPUT_BASE and target < EXTRA_OUTPUT_BASE + EXTRA_OUTPUTS and Value.flag(e[3]):
			return true
	return false

## Seed append-only movement/duck/jump output links without altering existing weights.
func _seed_movement(genome: Dictionary) -> void:
	var edges: Dictionary = genome["edges"]
	var sources: Array[int] = [8, 2, 3, 5, 7, 20, 31, EXTRA_INPUT_BASE + 7]
	for i in EXTRA_OUTPUTS:
		var target := EXTRA_OUTPUT_BASE + i
		var present := false
		for e: Array in edges.values():
			if Value.integer(e[1]) == target:
				present = true
				break
		if present:
			continue
		for source: int in sources:
			if edges.size() >= edge_budget:
				return
			if source == 8 or rng.randf() < 0.45:
				var mark := _mark(source, target)
				if not edges.has(mark):
					edges[mark] = [source, target, rng.randf_range(-0.45, 0.45), true, rng.randf_range(-0.02, 0.02)]

static func movement_outputs(memory: Dictionary) -> PackedFloat32Array:
	var result := PackedFloat32Array()
	result.resize(EXTRA_OUTPUTS)
	for i in EXTRA_OUTPUTS:
		result[i] = Value.number(memory.get(EXTRA_OUTPUT_BASE + i, 0.0))
	return result

## Stable, generation-frozen opponents: current peers and previous generation archive.
## Never use the live champion, which can change during a parallel worker batch.
func peer_for(trial_index: int) -> Dictionary:
	if trial_index == 0 or (trial_index == 1 and generation % 4 == 3):
		return {}
	if trial_index == 2:
		if generation % 3 == 2 and not style_map.is_empty():
			var keys := style_map.keys()
			keys.sort()
			var selected: Dictionary = style_map[keys[generation % keys.size()]]
			if generation % 6 == 5:
				for cell: Variant in keys:
					var candidate: Dictionary = style_map[cell]
					if rating(candidate) > rating(selected):
						selected = candidate
			else:
				# Prefer the historically hardest measured behavioral niche.
				var worst := 0.5
				for cell: Variant in keys:
					var entry: Array = rival_reference.get(cell, [0, 0.5])
					var count := Value.integer(entry[0])
					var rate := (Value.number(entry[1]) * float(count) + 2.0) / float(count + 4)
					if count >= 3 and rate < worst:
						worst = rate
						selected = style_map[cell]
			return selected.duplicate(true)
		if not archive.is_empty():
			return archive[generation % archive.size()].duplicate(true)
	var n := population.size()
	if n < 2:
		return {}
	var anchor := posmod(generation + trial_index - 1, n)
	# Common opponent for the generation, except the anchor itself.
	if anchor == cursor:
		anchor = (anchor + 1) % n
	return population[anchor].duplicate(true)

## Deadband prevents tiny fluctuations around the target from changing difficulty.
static func smooth_difficulty(current_value: float, observed: float, target: float, gain: float, limit: float) -> float:
	var error := clampf(observed, 0.0, 1.0) - target
	var excess := maxf(0.0, absf(error) - 0.05)
	return clampf(current_value + clampf(signf(error) * excess * gain, -limit, limit), 0.0, 1.0)

## The smoothed signal cannot move difficulty opposite to the latest result.
static func progress_difficulty(current_value: float, observed: float, outcome: float, gain: float, limit: float) -> float:
	var candidate := smooth_difficulty(current_value, observed, 0.5, gain, limit)
	if outcome > 0.5:
		return maxf(current_value, candidate)
	if outcome < 0.5:
		return minf(current_value, candidate)
	return current_value

func curriculum_parameters(trial_index: int) -> Vector2i:
	var d := clampf(curriculum + float(trial_index) * 0.08, 0.0, 1.0)
	return Vector2i(mini(2, floori(d * 3.0)), clampi(roundi(d * 9.0), 0, 9))

## A shared frozen weakness-targeted trial every fourth generation.
func scheduled_pair(trial_index: int) -> Vector2i:
	var normal := Trial.benchmark_pair(rng.seed, generation, trial_index)
	if trial_index != 0 or generation % 4 != 3 or matchup_reference.is_empty():
		return normal
	var keys := matchup_reference.keys()
	keys.sort()
	var worst := 0.5
	var chosen := normal
	for key: int in keys:
		var item: Array = matchup_reference[key]
		var own := floori(float(key) / float(Trial.ROSTER_SIZE))
		var rival := key % Trial.ROSTER_SIZE
		if own == rival or Value.integer(item[0]) < 3:
			continue
		var estimate := (Value.number(item[1]) * Value.number(item[0]) + 2.0) / (Value.number(item[0]) + 4.0)
		if estimate < worst:
			worst = estimate
			chosen = Vector2i(own, rival)
	return chosen

static func action_module(action: int) -> int:
	if action == 2:
		return 1
	if action in [0, 1, 3, 4, 25, 26, 27] or action >= OUTPUTS:
		return 0
	if action in [12, 22, 23, 24, 29]:
		return 3
	if action == OUTPUTS - 1:
		return 4
	return 2

static func sensor_module(index: int) -> int:
	if index in [2, 20, 21, 22, 23, 24, 36, 42 + CONTEXT_FEATURES, FEATURE_COUNT + 3]:
		return 0
	if index in [3, 4, 10, 13, 16, 18, 27, 31, 32, 33, FEATURE_COUNT, FEATURE_COUNT + 1, FEATURE_COUNT + 2]:
		return 1
	if index in [5, 9, 12, 14, 15, 17, 19, 29]:
		return 2
	if index in [7, 28, 35]:
		return 3
	return 4

func _has_context(genome: Dictionary) -> bool:
	for e: Array in (genome["edges"] as Dictionary).values():
		var source := Value.integer(e[0])
		if source >= CONTEXT_BASE and source < CONTEXT_BASE + CONTEXT_FEATURES and Value.flag(e[3]):
			return true
	return false

func _mark(a: int, b: int) -> int:
	var key := "%d:%d" % [a, b]
	if not marks.has(key):
		marks[key] = next_mark
		next_mark += 1
	return Value.integer(marks[key])

func _nodes(edges: Dictionary, include_all_inputs: bool = false, outputs_only: bool = false) -> Array[int]:
	var nodes: Array[int] = []
	var seen: Dictionary = {}
	for n in range(INPUTS if outputs_only else 0, FIRST_HIDDEN):
		nodes.append(n)
		seen[n] = true
	for i in EXTRA_OUTPUTS:
		var node := EXTRA_OUTPUT_BASE + i
		nodes.append(node)
		seen[node] = true
	if include_all_inputs and not outputs_only:
		for i in EXTRA_INPUTS:
			var node := EXTRA_INPUT_BASE + i
			nodes.append(node)
			seen[node] = true
	for item: Array in edges.values():
		for n: int in [Value.integer(item[0]), Value.integer(item[1])]:
			if not seen.has(n) and (not outputs_only or not _input_node(n)):
				nodes.append(n)
				seen[n] = true
	nodes.sort_custom(func(a: int, b: int) -> bool:
		var ra := Value.number(ranks[a])
		var rb := Value.number(ranks[b])
		return a < b if ra == rb else ra < rb)
	return nodes

## All forward edges use current activations; same/backward-rank edges use the
## previous decision's activations. Memory belongs to a match controller, not a genome.
static func edge_rate(genome: Dictionary, edge: Array) -> float:
	return clampf(Value.number(edge[4] if edge.size() == 5 else genome.get("plasticity", 0.0)), -PLASTIC_LIMIT, PLASTIC_LIMIT)

static func activate(kind: int, x: float) -> float:
	match kind:
		1: return x / (1.0 + absf(x))
		2: return clampf(x, -1.0, 1.0)
		3: return sin(x)
		_: return tanh(x)

static func reinforce(memory: Dictionary, reward: float, mix: float) -> void:
	var eligibility: Dictionary = memory.get("eligibility", {})
	var traces: Dictionary = memory.get("plastic_traces", {})
	for key: Variant in eligibility:
		traces[key] = clampf(Value.number(traces.get(key, 0.0)) + clampf(reward, -1.0, 1.0) * clampf(mix, 0.0, 1.0) * Value.number(eligibility[key]), -0.5, 0.5)
	memory["plastic_traces"] = traces
	memory.erase("eligibility")

static func phase_frames(genome: Dictionary, output: float) -> int:
	var tempo := clampf(Value.number(genome.get("tempo", 0.0)), -1.0, 1.0)
	var low := 2.0 + minf(0.0, tempo)
	var high := 8.0 + (4.0 if tempo > 0.0 else 3.0) * tempo
	return clampi(roundi(lerpf(low, high, clampf((output + 1.0) * 0.5, 0.0, 1.0))), 1, 12)

func evaluate(genome: Dictionary, features: PackedFloat32Array, memory: Dictionary = {}, reward: float = 0.0) -> PackedFloat32Array:
	var result := PackedFloat32Array()
	result.resize(OUTPUTS)
	if features.size() != INPUTS and features.size() != LEGACY_FEATURE_COUNT and features.size() != PREVIOUS_FEATURE_COUNT and features.size() != REV4_FEATURE_COUNT and features.size() != FEATURE_COUNT and features.size() != EXTENDED_FEATURE_COUNT:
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
	# Plasticity traces are controller-local and never modify inherited genes.
	var retention := clampf(Value.number(genome.get("retention", 0.0)), 0.0, MEMORY_LIMIT)
	var mix := clampf(Value.number(genome.get("reward_mix", 0.0)), 0.0, 1.0)
	if mix > 0.0:
		reinforce(memory, reward, mix)
	var traces: Dictionary = memory.get("plastic_traces", {})
	var next_traces: Dictionary = {}
	var eligibility: Dictionary = {}
	var genes: Dictionary = genome.get("node_genes", {})
	var slow: Dictionary = memory.get("long_memory", {})
	var next_slow: Dictionary = {}
	var module_signal := PackedFloat32Array()
	module_signal.resize(MODULES)
	var module_count := PackedInt32Array()
	module_count.resize(MODULES)
	for node: int in genes:
		var g: Array = genes[node]
		if g.size() == 7 and _hidden_node(node) and memory.has(node):
			var module := Value.integer(g[5], -1)
			if module >= 0 and module < MODULES:
				module_signal[module] += Value.number(memory[node])
				module_count[module] += 1
	for m in MODULES:
		module_signal[m] /= float(maxi(1, module_count[m]))
	var module_mix := clampf(Value.number(genome.get("module_mix", 0.0)), 0.0, 1.0)
	var focus := PackedFloat32Array([features[2], maxf(features[3], features[10]), maxf(features[5], features[12]), maxf(features[5], features[7]), 0.5])
	var mod_sum := 0.0
	var mod_count := 0
	for node: int in genes:
		var gene: Array = genes[node]
		if _hidden_node(node) and Value.number(gene[3]) != 0.0 and memory.has(node):
			mod_sum += Value.number(gene[3]) * Value.number(memory[node])
			mod_count += 1
	var gate := clampf(1.0 + mod_sum / float(maxi(1, mod_count)), 0.0, 2.0)
	for n in INPUTS:
		values[n] = features[n]
	for i in EXTRA_INPUTS:
		values[EXTRA_INPUT_BASE + i] = features[INPUTS + i] if INPUTS + i < features.size() else 0.0
	# Input activations are already populated; only evaluate computational nodes.
	for n: int in _nodes(edges, false, true):
		var total := 0.0
		var gene: Array = genes.get(n, [0, 0.0, 1.0, 0.0])
		var attention := Value.number(gene[6]) if gene.size() == 7 else 0.0
		var plastic_inputs: Array[Array] = []
		var node_edges: Array = incoming.get(n, [])
		for e: Array in node_edges:
			var a := Value.integer(e[0])
			var activation := Value.number(values.get(a, 0.0)) if Value.number(ranks[a]) < Value.number(ranks[n]) else Value.number(memory.get(a, 0.0))
			var trace := 0.0
			var rate := edge_rate(genome, e)
			var key := ""
			if rate != 0.0:
				key = "%d:%d" % [a, n]
				trace = Value.number(traces.get(key, 0.0))
			if attention != 0.0 and _input_node(a):
				var index := a if a < INPUTS else INPUTS + a - EXTRA_INPUT_BASE
				var m := sensor_module(index)
				activation *= clampf(1.0 + attention * (focus[m] - 0.5 + 0.5 * module_signal[m]), 0.25, 1.75)
			total += activation * (Value.number(e[2]) + trace)
			if rate != 0.0:
				plastic_inputs.append([key, rate * activation])
		if _output_node(n) and module_mix > 0.0:
			var m := action_module(n - INPUTS if n < FIRST_HIDDEN else OUTPUTS)
			total += module_mix * (module_signal[m] + 0.25 * module_signal[4])
		var output := activate(Value.integer(gene[0]), (total + Value.number(gene[1])) * Value.number(gene[2]))
		# Evolved retention gates hidden memory: strong new evidence opens the gate.
		if _hidden_node(n) and retention > 0.0:
			output = lerpf(output, Value.number(memory.get(n, 0.0)), retention * (1.0 - absf(output)))
		if _hidden_node(n) and gene.size() == 7:
			var decay := Value.number(gene[4])
			if decay > 0.0:
				var prior := Value.number(slow.get(n, 0.0))
				next_slow[n] = lerpf(output, prior, decay)
				output = lerpf(output, prior, decay * (1.0 - absf(output)))
		values[n] = output
		for item: Array in plastic_inputs:
			var key: String = item[0]
			var signal_value := Value.number(item[1]) * output * gate
			next_traces[key] = clampf(0.92 * Value.number(traces.get(key, 0.0)) + (1.0 - mix) * signal_value, -0.5, 0.5)
			if mix > 0.0:
				eligibility[key] = clampf(signal_value, -0.16, 0.16)
	for n in OUTPUTS:
		result[n] = Value.number(values[INPUTS + n])
	memory.clear()
	memory.merge(values)
	if not next_slow.is_empty():
		memory["long_memory"] = next_slow
	if not next_traces.is_empty():
		memory["plastic_traces"] = next_traces
	if not eligibility.is_empty():
		memory["eligibility"] = eligibility
	return result

func _mutate(genome: Dictionary) -> void:
	var edges: Dictionary = genome["edges"] as Dictionary
	for key: String in ["mutation_rate", "growth_rate", "weight_sigma"]:
		if rng.randf() < 0.30:
			genome[key] = clampf(Value.number(genome.get(key, 1.0)) * exp(rng.randfn(0.0, 0.20)), 0.25, 3.0)
	if rng.randf() < 0.25:
		genome["module_mix"] = clampf(Value.number(genome.get("module_mix", 0.0)) + rng.randfn(0.0, 0.15), 0.0, 1.0)
	var local_rate := clampf(mutation_scale * Value.number(genome.get("mutation_rate", 1.0)), 0.25, 2.0)
	var growth := clampf(mutation_scale * Value.number(genome.get("growth_rate", 1.0)), 0.25, 2.5)
	var sigma := clampf(mutation_scale * Value.number(genome.get("weight_sigma", 1.0)), 0.25, 1.8)
	if rng.randf() < 0.25:
		genome["plasticity"] = clampf(Value.number(genome.get("plasticity", 0.0)) + rng.randfn(0.0, 0.015 * mutation_scale), -PLASTIC_LIMIT, PLASTIC_LIMIT)
	if rng.randf() < 0.25:
		genome["retention"] = clampf(Value.number(genome.get("retention", 0.0)) + rng.randfn(0.0, 0.12 * mutation_scale), 0.0, MEMORY_LIMIT)
	if rng.randf() < 0.25:
		genome["reward_mix"] = clampf(Value.number(genome.get("reward_mix", 0.75)) + rng.randfn(0.0, 0.15), 0.0, 1.0)
	if rng.randf() < 0.25:
		genome["tempo"] = clampf(Value.number(genome.get("tempo", 0.0)) + rng.randfn(0.0, 0.18), -1.0, 1.0)
	var genes: Dictionary = genome.get("node_genes", {})
	for n in _nodes(edges):
		if _input_node(n) or rng.randf() >= minf(0.25, 0.08 * local_rate):
			continue
		var gene: Array = genes.get(n, [0, 0.0, 1.0, 0.0])
		if rng.randf() < 0.2:
			gene[0] = rng.randi_range(0, 3)
		gene[1] = clampf(Value.number(gene[1]) + rng.randfn(0.0, 0.12), -2.0, 2.0)
		gene[2] = clampf(Value.number(gene[2]) + rng.randfn(0.0, 0.15), 0.25, 3.0)
		if _hidden_node(n) and rng.randf() < 0.25:
			gene[3] = clampf(Value.number(gene[3]) + rng.randfn(0.0, 0.3), -1.0, 1.0)
		if gene.size() == 4:
			gene.append_array([0.0, -1, 0.0])
		if _hidden_node(n):
			if rng.randf() < 0.30:
				gene[4] = clampf(Value.number(gene[4]) + rng.randfn(0.0, 0.18), 0.0, 0.995)
			if rng.randf() < 0.15:
				gene[5] = rng.randi_range(-1, MODULES - 1)
		if rng.randf() < 0.30:
			gene[6] = clampf(Value.number(gene[6]) + rng.randfn(0.0, 0.25), -1.0, 1.0)
		genes[n] = gene
	genome["node_genes"] = genes
	for e: Array in edges.values():
		if e.size() == 4:
			e.append(edge_rate(genome, e))
		if rng.randf() < 0.20:
			e[4] = clampf(Value.number(e[4]) + rng.randfn(0.0, 0.012 * mutation_scale), -PLASTIC_LIMIT, PLASTIC_LIMIT)
		if rng.randf() < minf(0.85, 0.60 * local_rate):
			if rng.randf() < minf(0.08, 0.025 * local_rate):
				e[2] = rng.randf_range(-2.0, 2.0)
			else:
				var shift := clampf(rng.randfn(0.0, 0.30 * sigma), -0.75, 0.75)
				e[2] = clampf(Value.number(e[2]) + shift, -5.0, 5.0)
		if rng.randf() < minf(0.045, 0.012 * local_rate):
			e[3] = not Value.flag(e[3])
	if not has_movement_edges(genome):
		_seed_movement(genome)
	if edges.size() < edge_budget and rng.randf() < minf(0.65, 0.25 * growth):
		var nodes := _nodes(edges, true)
		var targets: Array[int] = []
		for node in nodes:
			if not _input_node(node):
				targets.append(node)
		for attempt in 20:
			# Explicitly sample recurrent sources as well as the large input set.
			var a := targets[rng.randi_range(0, targets.size() - 1)] if rng.randf() < 0.35 else nodes[rng.randi_range(0, nodes.size() - 1)]
			var b := targets[rng.randi_range(0, targets.size() - 1)]
			if Value.number(ranks[a]) >= Value.number(ranks[b]) and rng.randf() >= 0.65:
				continue
			var mark := _mark(a, b)
			if not edges.has(mark):
				edges[mark] = [a, b, rng.randf_range(-1.0, 1.0), true, rng.randf_range(-0.02, 0.02)]
				break
			elif not Value.flag((edges[mark] as Array)[3]):
				(edges[mark] as Array)[3] = true
				break
	if edges.size() + 2 > edge_budget or rng.randf() >= minf(0.4, 0.12 * growth):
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
		if next_node >= EXTRA_INPUT_BASE:
			return
		splits[old] = next_node
		ranks[next_node] = rank
		next_node += 1
	var node := Value.integer(splits[old])
	e[3] = false
	# Repeated historical splits reuse the node and existing evolved weights.
	var left := _mark(a, node)
	var right := _mark(node, b)
	if edges.has(left):
		(edges[left] as Array)[3] = true
	else:
		edges[left] = [a, node, 1.0, true, 0.0]
	if edges.has(right):
		(edges[right] as Array)[3] = true
	else:
		edges[right] = [node, b, Value.number(e[2]), true, edge_rate(genome, e)]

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
			delta += absf(Value.number(x[2]) - Value.number(y[2])) + 0.15 * absf(edge_rate(a, x) - edge_rate(b, y)) / PLASTIC_LIMIT
	# Distinguish historical excess from disjoint genes and enabled-state divergence.
	var max_a := -1
	var max_b := -1
	for mark: int in ea:
		max_a = maxi(max_a, mark)
	for mark: int in eb:
		max_b = maxi(max_b, mark)
	var excess := 0
	var disabled_delta := 0
	for mark: int in ea:
		if not eb.has(mark) and mark > max_b:
			excess += 1
		elif eb.has(mark) and Value.flag((ea[mark] as Array)[3]) != Value.flag((eb[mark] as Array)[3]):
			disabled_delta += 1
	for mark: int in eb:
		if not ea.has(mark) and mark > max_a:
			excess += 1
	var disjoint := ea.size() + eb.size() - 2 * shared - excess
	var norm := float(maxi(1, maxi(ea.size(), eb.size())))
	var trait_delta := 0.15 * absf(Value.number(a.get("plasticity", 0.0)) - Value.number(b.get("plasticity", 0.0))) / PLASTIC_LIMIT
	trait_delta += 0.15 * absf(Value.number(a.get("retention", 0.0)) - Value.number(b.get("retention", 0.0))) / MEMORY_LIMIT
	trait_delta += 0.1 * absf(Value.number(a.get("reward_mix", 0.0)) - Value.number(b.get("reward_mix", 0.0)))
	trait_delta += 0.05 * absf(Value.number(a.get("tempo", 0.0)) - Value.number(b.get("tempo", 0.0)))
	var ga: Dictionary = a.get("node_genes", {})
	var gb: Dictionary = b.get("node_genes", {})
	var union: Dictionary = ga.duplicate()
	union.merge(gb)
	var node_delta := 0.0
	for n: int in union:
		var x: Array = ga.get(n, [0, 0.0, 1.0, 0.0])
		var y: Array = gb.get(n, [0, 0.0, 1.0, 0.0])
		var x_decay := Value.number(x[4]) if x.size() == 7 else 0.0
		var y_decay := Value.number(y[4]) if y.size() == 7 else 0.0
		var x_module := Value.integer(x[5]) if x.size() == 7 else -1
		var y_module := Value.integer(y[5]) if y.size() == 7 else -1
		var x_attention := Value.number(x[6]) if x.size() == 7 else 0.0
		var y_attention := Value.number(y[6]) if y.size() == 7 else 0.0
		node_delta += absf(x_decay - y_decay) + (0.5 if x_module != y_module else 0.0) + 0.5 * absf(x_attention - y_attention)

		node_delta += (1.0 if x[0] != y[0] else 0.0) + absf(Value.number(x[1]) - Value.number(y[1])) / 4.0 + absf(Value.number(x[2]) - Value.number(y[2])) / 2.75 + absf(Value.number(x[3]) - Value.number(y[3])) / 2.0
	for key: String in ["mutation_rate", "growth_rate", "weight_sigma"]:
		trait_delta += 0.025 * absf(Value.number(a.get(key, 1.0)) - Value.number(b.get(key, 1.0)))
	trait_delta += 0.05 * absf(Value.number(a.get("module_mix", 0.0)) - Value.number(b.get("module_mix", 0.0)))
	trait_delta += 0.15 * node_delta / float(maxi(1, union.size()))
	return (2.0 * float(disjoint) + 1.5 * float(excess)) / norm + (0.5 * delta + 0.2 * float(disabled_delta)) / float(maxi(1, shared)) + trait_delta

func _cross(a: Dictionary, b: Dictionary) -> Dictionary:
	var ra := Value.integer(a.get("pareto_rank", 0))
	var rb := Value.integer(b.get("pareto_rank", 0))
	if rb < ra or (ra == rb and Value.number(b["score"]) > Value.number(a["score"])):
		return _cross(b, a)
	var ea: Dictionary = a["edges"] as Dictionary
	var eb: Dictionary = b["edges"] as Dictionary
	var child: Dictionary = {}
	for mark: int in ea:
		var x: Array = ea[mark] as Array
		var selected := x
		var source_parent := a
		if eb.has(mark):
			var y: Array = eb[mark] as Array
			if rng.randf() < 0.5:
				selected = y
				source_parent = b
			selected = selected.duplicate()
			if not Value.flag(x[3]) or not Value.flag(y[3]):
				selected[3] = rng.randf() >= 0.75
		child[mark] = selected.duplicate()
		if (child[mark] as Array).size() == 4:
			(child[mark] as Array).append(edge_rate(source_parent, selected))
	# Equally fit parents can contribute disjoint genes from either topology.
	if ra == rb and is_equal_approx(Value.number(a["score"]), Value.number(b["score"])):
		for mark: int in eb:
			if child.size() >= edge_budget:
				break
			if not child.has(mark) and rng.randf() < 0.5:
				child[mark] = (eb[mark] as Array).duplicate()
				if (child[mark] as Array).size() == 4:
					(child[mark] as Array).append(edge_rate(b, eb[mark] as Array))
	var genes: Dictionary = {}
	var ga: Dictionary = a.get("node_genes", {})
	var gb: Dictionary = b.get("node_genes", {})
	for n in _nodes(child):
		if _input_node(n):
			continue
		if ga.has(n) and gb.has(n):
			genes[n] = (ga[n] as Array).duplicate() if rng.randf() < 0.5 else (gb[n] as Array).duplicate()
		elif ga.has(n) or gb.has(n):
			genes[n] = ((ga[n] if ga.has(n) else gb[n]) as Array).duplicate()
	return {"edges": child, "score": 0.0, "node_genes": genes,
		"plasticity": lerpf(Value.number(a.get("plasticity", 0.0)), Value.number(b.get("plasticity", 0.0)), rng.randf()),
		"retention": lerpf(Value.number(a.get("retention", 0.0)), Value.number(b.get("retention", 0.0)), rng.randf()),
		"reward_mix": lerpf(Value.number(a.get("reward_mix", 0.0)), Value.number(b.get("reward_mix", 0.0)), rng.randf()),
		"tempo": lerpf(Value.number(a.get("tempo", 0.0)), Value.number(b.get("tempo", 0.0)), rng.randf()),
		"mutation_rate": lerpf(Value.number(a.get("mutation_rate", 1.0)), Value.number(b.get("mutation_rate", 1.0)), rng.randf()),
		"growth_rate": lerpf(Value.number(a.get("growth_rate", 1.0)), Value.number(b.get("growth_rate", 1.0)), rng.randf()),
		"weight_sigma": lerpf(Value.number(a.get("weight_sigma", 1.0)), Value.number(b.get("weight_sigma", 1.0)), rng.randf()),
		"module_mix": lerpf(Value.number(a.get("module_mix", 0.0)), Value.number(b.get("module_mix", 0.0)), rng.randf()),
		"elo": lerpf(ELO_INITIAL, (rating(a) + rating(b)) * 0.5, 0.8)}

static func rating(genome: Dictionary) -> float:
	return Value.number(genome.get("elo", ELO_INITIAL), ELO_INITIAL)

static func elo_update(current_rating: float, opponent_rating: float, outcome: float) -> float:
	var expected := 1.0 / (1.0 + pow(10.0, (opponent_rating - current_rating) / 400.0))
	return clampf(current_rating + 24.0 * (clampf(outcome, 0.0, 1.0) - expected), 100.0, 3000.0)

static func style_cell(v: PackedFloat32Array) -> int:
	if v.size() != Trial.DESCRIPTOR_SIZE:
		return -1
	var attack := clampi(floori(v[Trial.ACTIONS] * 4.0), 0, 3)
	var defense := clampi(floori(v[Trial.ACTIONS + 4] * 4.0), 0, 3)
	var distance := clampi(floori(v[Trial.ACTIONS + 2] * 4.0), 0, 3)
	return attack * 16 + defense * 4 + distance

func _map_remember(genome: Dictionary) -> void:
	var descriptor: PackedFloat32Array = genome.get("descriptor", PackedFloat32Array())
	var cell := style_cell(descriptor)
	if cell < 0:
		return
	if not style_map.has(cell) or Value.number(genome["score"]) > Value.number((style_map[cell] as Dictionary)["score"]):
		style_map[cell] = genome.duplicate(true)

func current() -> Dictionary:
	return population[cursor]

func best() -> Dictionary:
	return current() if champion.is_empty() else champion

## Three reports are averaged before the cursor can advance.
func record_trial(report: Dictionary) -> bool:
	if not Trial.report_valid(report):
		return false
	pending_trials.append(report.duplicate(true))
	if report.has("opponent") and report.has("outcome"):
		var own := Value.integer(report["character"])
		var rival := Value.integer(report["opponent"])
		if own < Trial.ROSTER_SIZE and rival < Trial.ROSTER_SIZE:
			var key := own * Trial.ROSTER_SIZE + rival
			var item: Array = matchup_stats.get(key, [0, 0.5])
			var count := mini(200, Value.integer(item[0]) + 1)
			matchup_stats[key] = [count, lerpf(Value.number(item[1]), Value.number(report["outcome"]), 1.0 / float(count))]
	if report.has("peer_style") and report.has("outcome"):
		var cell := Value.integer(report["peer_style"])
		var item: Array = rival_stats.get(cell, [0, 0.5])
		var count := mini(200, Value.integer(item[0]) + 1)
		rival_stats[cell] = [count, lerpf(Value.number(item[1]), Value.number(report["outcome"]), 1.0 / float(count))]
	# Frozen peer rating; only coordinator updates the evaluated genome.
	if Value.flag(report.get("peer", false)) and report.has("peer_elo") and report.has("outcome"):
		var genome := current()
		genome["elo_next"] = elo_update(Value.number(genome.get("elo_next", rating(genome))), Value.number(report["peer_elo"]), Value.number(report["outcome"]))
	if not Value.flag(report.get("peer", false)):
		Trial.observe(difficulty_stats, report)
		if report.has("outcome"):
			curriculum_sum += Value.number(report["outcome"])
			curriculum_count += 1
	if pending_trials.size() < Trial.MATCHES:
		return true
	var descriptor := PackedFloat32Array()
	var descriptor_size := Trial.DESCRIPTOR_SIZE
	for r: Dictionary in pending_trials:
		descriptor_size = mini(descriptor_size, (r["descriptor"] as PackedFloat32Array).size())
	descriptor.resize(descriptor_size)
	var objectives := PackedFloat32Array()
	objectives.resize(Trial.OBJECTIVES)
	var total := 0.0
	var worst := INF
	var candidates: Dictionary = {}
	var win_rate := 0.0
	var worst_outcome := 1.0
	for r: Dictionary in pending_trials:
		var outcome := Value.number(r.get("outcome", 0.5))
		win_rate += outcome / float(Trial.MATCHES)
		worst_outcome = minf(worst_outcome, outcome)
		var adjusted := Value.number(r["score"])
		if not Value.flag(r.get("peer", false)):
			adjusted += Trial.correction(difficulty_reference, Value.integer(r["group"]), Value.integer(r["level"]))
			adjusted += Trial.matchup_correction(matchup_reference, Value.integer(r["character"]), Value.integer(r.get("opponent", -1), -1))
		elif r.has("peer_elo"):
			adjusted += Trial.peer_correction(Value.number(r["peer_elo"], ELO_INITIAL))
		total += adjusted
		worst = minf(worst, adjusted)
		var behavior: PackedFloat32Array = r["descriptor"]
		var metrics: PackedFloat32Array = r["objectives"]
		for i in descriptor_size:
			descriptor[i] += behavior[i] / float(Trial.MATCHES)
		for i in Trial.OBJECTIVES:
			objectives[i] += metrics[i] / float(Trial.MATCHES)
		var character := Value.integer(r["character"])
		if not candidates.has(character):
			candidates[character] = []
		for c: Dictionary in (r["combos"] as Array):
			Trial.remember_combo(candidates[character] as Array, c)
		_remember_character(current(), character, adjusted)
	var novelty := Trial.novelty(descriptor, novelty_history)
	var average := total / float(Trial.MATCHES)
	# Bounded robustness cost: avoid selecting specialists that collapse in one trial.
	var fitness := average - clampf((average - worst) * 0.08, 0.0, 12.0) + 12.0 * objectives[0] + 8.0 * objectives[1] + 5.0 * objectives[2] + 8.0 * novelty * (0.25 + 0.75 * objectives[0])
	var punishment := descriptor[Trial.ACTIONS + 5] if descriptor.size() == Trial.DESCRIPTOR_SIZE else 0.0
	var combos := descriptor[Trial.ACTIONS + 6] if descriptor.size() == Trial.DESCRIPTOR_SIZE else 0.0
	current()["selection_metrics"] = PackedFloat32Array([objectives[0], objectives[1], punishment, combos, worst_outcome, win_rate])
	fitness -= minf(8.0, 0.02 * float(maxi(0, (current()["edges"] as Dictionary).size() - BASE_EDGES)))
	pending_trials.clear()
	record(fitness, -1, objectives, descriptor, candidates)
	return true

func combo_hint(character: int, previous: int) -> int:
	for c: Dictionary in (combo_bank.get(character, []) as Array):
		var actions: PackedInt32Array = c["actions"]
		if actions[0] == previous:
			return actions[1]
	return -1

func _remember_character(genome: Dictionary, character: int, score: float) -> void:
	if character >= 0 and character < CHARACTER_LIMIT:
		if not character_archive.has(character) or score > Value.number((character_archive[character] as Dictionary)["score"]):
			var donor := genome.duplicate(true)
			donor["score"] = score
			character_archive[character] = donor

func record(score: float, character: int = -1, objectives: PackedFloat32Array = PackedFloat32Array(), descriptor: PackedFloat32Array = PackedFloat32Array(), candidates: Dictionary = {}) -> void:
	if not is_finite(score):
		return
	var genome := current()
	genome["score"] = score
	_remember_character(genome, character, score)
	genome["objectives"] = objectives
	genome["descriptor"] = descriptor
	genome["combo_candidates"] = candidates
	if score > champion_score:
		champion_score = score
		champion = current().duplicate(true)
	cursor += 1
	if cursor == population.size():
		_evolve()

## Archive diverse generation champions; never share mutable edges.
func _remember(genome: Dictionary) -> void:
	for i in archive.size():
		if _distance(genome, archive[i]) < 0.20:
			if Value.number(genome["score"]) > Value.number(archive[i]["score"]):
				archive[i] = genome.duplicate(true)
				archive.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return Value.number(a["score"]) > Value.number(b["score"]))
			return
	archive.append(genome.duplicate(true))
	archive.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return Value.number(a["score"]) > Value.number(b["score"]))
	if archive.size() > ARCHIVE_LIMIT:
		archive.pop_back()

## Donors share this population's innovation registry; copy matching and novel connections.
func _transfer(parent: Dictionary, donor: Dictionary) -> Dictionary:
	var child := _offspring_seed(parent)
	var edges: Dictionary = child["edges"] as Dictionary
	var donor_edges: Dictionary = donor["edges"] as Dictionary
	for mark: int in donor_edges:
		if rng.randf() < 0.20 and (edges.has(mark) or edges.size() < edge_budget):
			var inherited: Array = (donor_edges[mark] as Array).duplicate()
			if inherited.size() == 4:
				inherited.append(edge_rate(donor, inherited))
			edges[mark] = inherited
			var genes: Dictionary = child.get("node_genes", {})
			var donor_genes: Dictionary = donor.get("node_genes", {})
			for n: Variant in [inherited[0], inherited[1]]:
				if donor_genes.has(n):
					genes[n] = (donor_genes[n] as Array).duplicate()
			child["node_genes"] = genes
	child["score"] = 0.0
	return child

## Remove disabled, exactly zero-weight or output-disconnected links.
## Keep innovation IDs; never prune elites.
func _prune(genome: Dictionary) -> void:
	var edges: Dictionary = genome["edges"] as Dictionary
	var reachable: Dictionary = {}
	for n in range(INPUTS, FIRST_HIDDEN):
		reachable[n] = true
	for i in EXTRA_OUTPUTS:
		reachable[EXTRA_OUTPUT_BASE + i] = true
	# Modulators affect outputs indirectly through learning, even without an
	# ordinary forward path to an output neuron.
	var genes: Dictionary = genome.get("node_genes", {})
	for n: int in genes:
		if _hidden_node(n) and (Value.number((genes[n] as Array)[3]) != 0.0 or ((genes[n] as Array).size() == 7 and Value.integer((genes[n] as Array)[5], -1) >= 0)):
			reachable[n] = true
	var changed := true
	while changed:
		changed = false
		for e: Array in edges.values():
			if Value.flag(e[3]) and (Value.number(e[2]) != 0.0 or edge_rate(genome, e) != 0.0) and reachable.has(e[1]) and not reachable.has(e[0]):
				reachable[e[0]] = true
				changed = true
	for key: Variant in edges.keys():
		var e: Array = edges[key]
		if not Value.flag(e[3]) or (Value.number(e[2]) == 0.0 and edge_rate(genome, e) == 0.0) or not reachable.has(e[1]):
			edges.erase(key)

func _specialist(index: int) -> Dictionary:
	var best_genome: Dictionary = {}
	var best_metric := -1.0
	for genome: Dictionary in population:
		var objectives: PackedFloat32Array = genome.get("objectives", PackedFloat32Array())
		if objectives.size() == Trial.OBJECTIVES and objectives[index] > best_metric:
			best_genome = genome
			best_metric = objectives[index]
	return best_genome

func _update_behavior_archives() -> void:
	var ranked: Array[Dictionary] = []
	var generation_behaviors: Array[PackedFloat32Array] = []
	for genome: Dictionary in population:
		var behavior: PackedFloat32Array = genome.get("descriptor", PackedFloat32Array())
		if Trial.descriptor_valid(behavior):
			generation_behaviors.append(behavior)
	for genome: Dictionary in population:
		var descriptor: PackedFloat32Array = genome.get("descriptor", PackedFloat32Array())
		if Trial.descriptor_valid(descriptor):
			ranked.append({"descriptor": descriptor, "novelty": Trial.novelty(descriptor, novelty_history) + Trial.novelty(descriptor, generation_behaviors)})
		var candidates: Dictionary = genome.get("combo_candidates", {})
		for character: Variant in candidates:
			if not combo_bank.has(character):
				combo_bank[character] = []
			for c: Dictionary in (candidates[character] as Array):
				Trial.remember_combo(combo_bank[character] as Array, c)
	ranked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return Value.number(a["novelty"]) > Value.number(b["novelty"]))
	var added := 0
	for item in ranked:
		if added >= 4:
			break
		var descriptor: PackedFloat32Array = item["descriptor"]
		var distinct := true
		for other: PackedFloat32Array in novelty_history:
			if Trial.distance(descriptor, other) < 0.025:
				distinct = false
				break
		if distinct:
			novelty_history.append(descriptor.duplicate())
			added += 1
			if novelty_history.size() > Trial.NOVELTY_LIMIT:
				novelty_history.pop_front()
	difficulty_reference = difficulty_stats.duplicate(true)

func _offspring_seed(genome: Dictionary) -> Dictionary:
	return {"edges": (genome["edges"] as Dictionary).duplicate(true), "score": 0.0,
		"plasticity": Value.number(genome.get("plasticity", 0.0)), "retention": Value.number(genome.get("retention", 0.0)),
		"reward_mix": Value.number(genome.get("reward_mix", 0.0)), "tempo": Value.number(genome.get("tempo", 0.0)),
		"mutation_rate": Value.number(genome.get("mutation_rate", 1.0)), "growth_rate": Value.number(genome.get("growth_rate", 1.0)),
		"weight_sigma": Value.number(genome.get("weight_sigma", 1.0)), "module_mix": Value.number(genome.get("module_mix", 0.0)),
		"elo": Value.number(genome.get("elo_next", rating(genome))), "node_genes": (genome.get("node_genes", {}) as Dictionary).duplicate(true)}

## Select a strong exemplar for each emergent style, not scripted policies.
## One conservative descendant retains all topology and traits; only a small
## number of enabled weights move. Never mutate the parent or its archive.
func _gentle_offspring(parent: Dictionary) -> Dictionary:
	var child := _offspring_seed(parent)
	var edges: Dictionary = child["edges"]
	var enabled: Array[int] = []
	for mark: int in edges:
		var edge: Array = edges[mark]
		if Value.flag(edge[3]):
			enabled.append(mark)
	for i in mini(4, enabled.size()):
		var index := rng.randi_range(i, enabled.size() - 1)
		var mark := enabled[index]
		enabled[index] = enabled[i]
		enabled[i] = mark
		var edge: Array = edges[mark]
		var weight := Value.number(edge[2])
		if absf(weight) <= 5.0:
			edge[2] = clampf(weight + clampf(rng.randfn(0.0, 0.08), -0.2, 0.2), -5.0, 5.0)
	return child

func _style_elite(style: int) -> Dictionary:
	var best_genome: Dictionary = {}
	var best_metric := -INF
	for i in maxi(1, floori(float(population.size()) * 0.5)):
		var genome := population[i]
		var v: PackedFloat32Array = genome.get("descriptor", PackedFloat32Array())
		if v.size() != Trial.DESCRIPTOR_SIZE:
			continue
		var a := Trial.ACTIONS
		var metric := v[a] + v[a + 5] - v[a + 7]
		if style == 1:
			metric = v[a + 4] + v[a + 5] - v[a]
		elif style == 2:
			metric = v[a + 1] + v[a + 3] - v[a + 7]
		if metric > best_metric:
			best_metric = metric
			best_genome = genome
	return best_genome

## Gradually simplify only offspring; preserve at least one input per target.
func _compact(genome: Dictionary, budget: int) -> void:
	var edges: Dictionary = genome["edges"]
	if edges.size() <= budget:
		return
	_prune(genome)
	var incoming: Dictionary = {}
	for e: Array in edges.values():
		incoming[e[1]] = Value.integer(incoming.get(e[1], 0)) + 1
	var keys: Array = edges.keys()
	keys.sort_custom(func(a: int, b: int) -> bool: return absf(Value.number((edges[a] as Array)[2])) < absf(Value.number((edges[b] as Array)[2])))
	var removed := 0
	for key: int in keys:
		if edges.size() <= budget or removed >= 4:
			break
		var e: Array = edges[key]
		if absf(Value.number(e[2])) < 0.15 and absf(edge_rate(genome, e)) < 0.01 and Value.integer(incoming[e[1]]) > 1:
			incoming[e[1]] = Value.integer(incoming[e[1]]) - 1
			edges.erase(key)
			removed += 1

func _evolve() -> void:
	if champion.has("elo_next"):
		champion["elo"] = champion["elo_next"]
		champion.erase("elo_next")
	for genome: Dictionary in population:
		if genome.has("elo_next"):
			genome["elo"] = genome["elo_next"]
			genome.erase("elo_next")
		_map_remember(genome)
	population.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return Value.number(a["score"]) > Value.number(b["score"]))
	var best_genome: Dictionary = population[0]
	var best_score := Value.number(best_genome["score"])
	_remember(best_genome)
	_update_behavior_archives()
	matchup_reference = matchup_stats.duplicate(true)
	rival_reference = rival_stats.duplicate(true)
	var fronts := Trial.pareto_fronts(population)
	for i in population.size():
		population[i]["pareto_rank"] = fronts[i]
	# Only CPU outcomes change the curriculum, once per completed generation.
	if curriculum_count > 0:
		var win_rate := curriculum_sum / float(curriculum_count)
		var confidence := minf(1.0, float(curriculum_count) / 8.0)
		curriculum = smooth_difficulty(curriculum, win_rate, 0.55, 0.15 * confidence, 0.04)
	curriculum_sum = 0.0
	curriculum_count = 0
	var offense := _specialist(0)
	var defense := _specialist(1)
	var survival := _specialist(2)
	var target_size := population.size()
	if best_score > generation_best + 0.5:
		if generation >= 4 and generation % 4 == 0 and (best_genome["edges"] as Dictionary).size() >= roundi(float(edge_budget) * 0.85):
			edge_budget = mini(MAX_EDGES, edge_budget + 64)
		generation_best = best_score
		stagnation = 0
		target_size = maxi(MIN_SIZE, target_size - 4)
	else:
		stagnation += 1
		if stagnation % 4 == 0:
			target_size = mini(MAX_SIZE, target_size + 8)
	mutation_scale = clampf(0.85 + Value.number(stagnation) * 0.18, 0.85, 2.5)
	var species: Array[Array] = []
	for genome: Dictionary in population:
		var closest := -1
		var nearest := threshold
		for i in species.size():
			var distance := _distance(genome, species[i][0] as Dictionary)
			if distance < nearest:
				closest = i
				nearest = distance
		if closest < 0:
			species.append([genome])
		else:
			species[closest].append(genome)
	species_count = species.size()
	# Higher compatibility threshold merges species; lower threshold separates them.
	var target_species := clampi(roundi(sqrt(float(target_size))), 4, 8)
	threshold = clampf(threshold + clampf(float(species_count - target_species) * 0.045, -0.18, 0.18), 0.25, 4.0)
	# Increase exploration when the population collapses into too few species.
	mutation_scale = clampf(mutation_scale + maxf(0.0, float(target_species - species_count)) * 0.07, 0.85, 2.5)
	var worst_genome: Dictionary = population[population.size() - 1]
	var floor_score := Value.number(worst_genome["score"])
	var score_span := maxf(1.0, best_score - floor_score)
	var weights := PackedFloat32Array()
	var total := 0.0
	for group: Array in species:
		var weight := 0.0
		group.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			var ra := Value.integer(a.get("pareto_rank", 0))
			var rb := Value.integer(b.get("pareto_rank", 0))
			return Value.number(a["score"]) > Value.number(b["score"]) if ra == rb else ra < rb)
		for member: Dictionary in group:
			var quality := clampf((Value.number(member["score"]) - floor_score) / score_span, 0.0, 1.0)
			weight += (0.10 + sqrt(quality)) / (1.0 + float(Value.integer(member.get("pareto_rank", 0))))
		weight /= float(group.size())
		# Small species retain a bounded chance to reproduce even at low fitness.
		weight = maxf(0.08, weight)
		total += weight
		weights.append(total)
	var next: Array[Dictionary] = []
	var elite := _offspring_seed(population[0])
	next.append(elite)
	# Preserve the global champion and distinct species elites, with a bounded quota.
	if not champion.is_empty():
		var preserved := _offspring_seed(champion)
		if preserved != elite:
			next.append(preserved)
	var elite_limit := maxi(2, floori(float(target_size) / 3.0))
	# Rotate through species when the budget cannot retain them all. Group zero
	# may have a Pareto specialist different from the scalar champion.
	for offset in species.size():
		if next.size() >= elite_limit:
			break
		var index := (generation + offset) % species.size()
		var candidate: Dictionary = species[index][0] as Dictionary
		var distinct := true
		for kept: Dictionary in next:
			if _distance(candidate, kept) < 0.001:
				distinct = false
				break
		if distinct:
			next.append(_offspring_seed(candidate))
	# Co-evolve specialist elites within the shared innovation registry.
	for specialist: Dictionary in [offense, defense, survival, _style_elite(0), _style_elite(1), _style_elite(2)]:
		if specialist.is_empty():
			continue
		var distinct := true
		for kept: Dictionary in next:
			if _distance(specialist, kept) < 0.001:
				distinct = false
				break
		if distinct and next.size() < target_size - maxi(2, floori(float(target_size) / 4.0)):
			next.append(_offspring_seed(specialist))
	# Every fourth stagnant generation, inject fresh structures and an archive seed.
	if (stagnation > 0 and stagnation % 4 == 0) or (stagnation >= 2 and species_count <= 2):
		recovery_count += 1
		for i in mini(maxi(2, floori(float(target_size) / 8.0)), maxi(0, target_size - next.size() - 1)):
			next.append(_fresh_genome())
		if not archive.is_empty() and next.size() < target_size:
			# Prefer an archived policy far from the current elite; keep the
			# archived original intact and mutate only the revived copy.
			var donor_index := 0
			var farthest := -1.0
			for i in archive.size():
				var separation := _distance(archive[i], elite)
				if separation > farthest:
					farthest = separation
					donor_index = i
			var revived := _offspring_seed(archive[donor_index])
			_mutate(revived)
			next.append(revived)
	if next.size() < target_size:
		next.append(_gentle_offspring(champion if not champion.is_empty() else elite))
	var donors := character_archive.keys()
	donors.sort()
	var cells := style_map.keys()
	cells.sort()
	while next.size() < target_size:
		var draw := rng.randf() * total
		var index := 0
		while index < weights.size() - 1 and draw > weights[index]:
			index += 1
		var group: Array = species[index]
		var pool := maxi(1, ceili(float(group.size()) * 0.5))
		if stagnation >= 4:
			pool = maxi(pool, ceili(float(group.size()) * 0.75))
		var a: Dictionary = group[rng.randi_range(0, pool - 1)] as Dictionary
		var b: Dictionary = group[rng.randi_range(0, pool - 1)] as Dictionary
		# Rare inter-species mating explores new combinations without removing elites.
		if species.size() > 1 and rng.randf() < minf(0.15, 0.035 * mutation_scale):
			var other: Array = species[(index + rng.randi_range(1, species.size() - 1)) % species.size()]
			b = other[0] as Dictionary
		var child := _cross(a, b)
		if not cells.is_empty() and rng.randf() < 0.20:
			var exemplar: Dictionary = style_map[cells[rng.randi_range(0, cells.size() - 1)]]
			child = _offspring_seed(exemplar)
			child["elo"] = lerpf(ELO_INITIAL, rating(exemplar), 0.8)
		if not offense.is_empty() and not defense.is_empty() and rng.randf() < 0.15:
			child = _transfer(_cross(offense, defense), defense)
		if donors.size() >= 2 and rng.randf() < 0.20:
			var donor: Dictionary = character_archive[donors[rng.randi_range(0, donors.size() - 1)]] as Dictionary
			child = _transfer(child, donor)
		if not _has_context(child):
			_seed_context(child)
		_seed_history(child)
		_seed_prediction(child)
		_mutate(child)
		if rng.randf() < 0.05 or (child["edges"] as Dictionary).size() >= edge_budget - 2:
			_prune(child)
		# Expand search during plateaus; favor smaller networks during progress.
		_compact(child, clampi(320 + stagnation * 12 + edge_budget - BASE_EDGES, 320, edge_budget))
		_clean_node_genes(child)
		child["elo"] = lerpf(ELO_INITIAL, rating(child), 0.9)
		next.append(child)
	population = next
	cursor = 0
	generation += 1

func _clean_node_genes(genome: Dictionary) -> void:
	var genes: Dictionary = genome.get("node_genes", {})
	var active := _nodes(genome["edges"] as Dictionary)
	for n: Variant in genes.keys():
		if not active.has(n):
			genes.erase(n)

func snapshot() -> Dictionary:
	return {"schema": SCHEMA, "revision": REVISION, "archive": archive, "character_archive": character_archive, "style_map": style_map,
		"edge_budget": edge_budget, "matchup_stats": matchup_stats, "matchup_reference": matchup_reference,
		"rival_stats": rival_stats, "rival_reference": rival_reference,
		"recovery_count": recovery_count, "curriculum": curriculum, "curriculum_sum": curriculum_sum, "curriculum_count": curriculum_count, "pending_trials": pending_trials, "novelty_history": novelty_history,
		"combo_bank": combo_bank, "difficulty_stats": difficulty_stats, "difficulty_reference": difficulty_reference, "threshold": threshold, "mutation_scale": mutation_scale,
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
	var saved_ranks: Dictionary = (data["ranks"] as Dictionary).duplicate(true)
	for i in EXTRA_INPUTS:
		saved_ranks[EXTRA_INPUT_BASE + i] = 0.0
	for i in EXTRA_OUTPUTS:
		saved_ranks[EXTRA_OUTPUT_BASE + i] = 1.0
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
	var revision := Value.integer(data.get("revision", 0), -1)
	if revision < 0 or revision > REVISION:
		return false
	if not data.get("archive", []) is Array or not data.get("character_archive", {}) is Dictionary:
		return false
	var saved_archive: Array = data.get("archive", []) as Array
	var saved_characters: Dictionary = data.get("character_archive", {}) as Dictionary
	if saved_archive.size() > ARCHIVE_LIMIT or saved_characters.size() > CHARACTER_LIMIT:
		return false
	for key: Variant in saved_characters:
		if not key is int or Value.integer(key) < 0 or Value.integer(key) >= CHARACTER_LIMIT:
			return false
	var saved_trials: Variant = data.get("pending_trials", [])
	var saved_history: Variant = data.get("novelty_history", [])
	var saved_bank: Variant = data.get("combo_bank", {})
	if not saved_trials is Array or not saved_history is Array or not Trial.bank_valid(saved_bank):
		return false
	if (saved_trials as Array).size() >= Trial.MATCHES or (saved_history as Array).size() > Trial.NOVELTY_LIMIT:
		return false
	for report: Variant in (saved_trials as Array):
		if not Trial.report_valid(report):
			return false
	for descriptor: Variant in (saved_history as Array):
		if not Trial.descriptor_valid(descriptor):
			return false
	if not Trial.stats_valid(data.get("difficulty_stats", {})) or not Trial.stats_valid(data.get("difficulty_reference", {})):
		return false
	if not data.get("style_map", {}) is Dictionary:
		return false
	var saved_map: Dictionary = data.get("style_map", {})
	if saved_map.size() > MAP_LIMIT:
		return false
	for cell: Variant in saved_map:
		if not cell is int or Value.integer(cell) < 0 or Value.integer(cell) >= MAP_LIMIT:
			return false
	var saved_budget := Value.integer(data.get("edge_budget", BASE_EDGES), -1)
	if saved_budget < BASE_EDGES or saved_budget > MAX_EDGES or not Trial.matchups_valid(data.get("matchup_stats", {})) or not Trial.matchups_valid(data.get("matchup_reference", {})):
		return false
	if not Trial.matchups_valid(data.get("rival_stats", {}), MAP_LIMIT) or not Trial.matchups_valid(data.get("rival_reference", {}), MAP_LIMIT):
		return false
	var all_genomes := saved.duplicate()
	all_genomes.append_array(saved_map.values())
	all_genomes.append_array(saved_archive)
	all_genomes.append_array(saved_characters.values())
	var saved_champion: Dictionary = data["champion"] as Dictionary
	if not saved_champion.is_empty():
		all_genomes.append(saved_champion)
	for item: Variant in all_genomes:
		if not item is Dictionary:
			return false
		var g: Dictionary = item as Dictionary
		if not g.get("edges") is Dictionary or not is_finite(Value.number(g.get("score"), NAN)):
			return false
		for key: String in ["objectives", "descriptor"]:
			if g.has(key):
				if not g[key] is PackedFloat32Array:
					return false
				if (g[key] as PackedFloat32Array).size() != 0:
					if key == "objectives" and not Trial.vector_valid(g[key], Trial.OBJECTIVES):
						return false
					if key == "descriptor" and not Trial.descriptor_valid(g[key]):
						return false
		if g.has("combo_candidates") and not Trial.bank_valid(g["combo_candidates"]):
			return false
		for trait_key: String in ["plasticity", "retention"]:
			var value := Value.number(g.get(trait_key, 0.0), NAN)
			if not is_finite(value) or (trait_key == "plasticity" and absf(value) > PLASTIC_LIMIT) or (trait_key == "retention" and (value < 0.0 or value > MEMORY_LIMIT)):
				return false
		for trait_key: String in ["reward_mix", "tempo", "elo", "elo_next"]:
			if not g.has(trait_key):
				continue
			var value := Value.number(g[trait_key], NAN)
			if not is_finite(value) or (trait_key == "reward_mix" and (value < 0.0 or value > 1.0)) or (trait_key == "tempo" and absf(value) > 1.0) or (trait_key.begins_with("elo") and (value < 100.0 or value > 3000.0)):
				return false
		for key: String in ["mutation_rate", "growth_rate", "weight_sigma", "module_mix"]:
			if not g.has(key):
				continue
			var v := Value.number(g[key], NAN)
			if not is_finite(v) or (key == "module_mix" and (v < 0.0 or v > 1.0)) or (key != "module_mix" and (v < 0.25 or v > 3.0)):
				return false
		if g.has("selection_metrics") and not Trial.vector_valid(g["selection_metrics"], 6):
			return false
		if not g.get("node_genes", {}) is Dictionary:
			return false
		var genes: Dictionary = g.get("node_genes", {})
		if genes.size() > OUTPUTS + EXTRA_OUTPUTS + 2 * MAX_EDGES:
			return false
		for node: Variant in genes:
			if not node is int or not saved_ranks.has(node) or _input_node(Value.integer(node)) or not genes[node] is Array:
				return false
			var gene: Array = genes[node]
			if (gene.size() != 4 and gene.size() != 7) or not gene[0] is int or Value.integer(gene[0]) < 0 or Value.integer(gene[0]) > 3:
				return false
			if gene.size() == 7:
				var decay := Value.number(gene[4], NAN)
				var attention := Value.number(gene[6], NAN)
				if not is_finite(decay) or decay < 0.0 or decay > 0.995 or not gene[5] is int or Value.integer(gene[5]) < -1 or Value.integer(gene[5]) >= MODULES or not is_finite(attention) or absf(attention) > 1.0:
					return false
				if _output_node(Value.integer(node)) and (decay != 0.0 or Value.integer(gene[5]) != -1):
					return false
			var bias := Value.number(gene[1], NAN)
			var response := Value.number(gene[2], NAN)
			var mod := Value.number(gene[3], NAN)
			if not is_finite(bias) or absf(bias) > 2.0 or not is_finite(response) or response < 0.25 or response > 3.0 or not is_finite(mod) or absf(mod) > 1.0 or (_output_node(Value.integer(node)) and mod != 0.0):
				return false
		var edges: Dictionary = g["edges"] as Dictionary
		if edges.size() > saved_budget:
			return false
		for raw: Variant in edges.values():
			if not raw is Array:
				return false
			var e: Array = raw as Array
			if (e.size() != 4 and e.size() != 5) or not saved_ranks.has(e[0]) or not saved_ranks.has(e[1]):
				return false
			if not e[0] is int or not e[1] is int or not e[3] is bool:
				return false
			if Value.integer(e[0], -1) < 0 or _input_node(Value.integer(e[1], -1)) or not is_finite(Value.number(e[2], NAN)):
				return false
			if e.size() == 5 and (not is_finite(Value.number(e[4], NAN)) or absf(Value.number(e[4])) > PLASTIC_LIMIT):
				return false
	var saved_threshold := Value.number(data.get("threshold", THRESHOLD), NAN)
	var saved_scale := Value.number(data.get("mutation_scale", 1.0), NAN)
	var saved_best := Value.number(data.get("generation_best", -1.0e20), NAN)
	if not is_finite(saved_threshold) or not is_finite(saved_scale) or not is_finite(saved_best):
		return false
	var saved_curriculum := Value.number(data.get("curriculum", 0.15), NAN)
	var saved_sum := Value.number(data.get("curriculum_sum", 0.0), NAN)
	var saved_count := Value.integer(data.get("curriculum_count", 0), -1)
	if not is_finite(saved_curriculum) or saved_curriculum < 0.0 or saved_curriculum > 1.0 or not is_finite(saved_sum) or saved_count < 0 or saved_count > MAX_SIZE * Trial.MATCHES or saved_sum < 0.0 or saved_sum > float(saved_count):
		return false
	edge_budget = saved_budget
	matchup_stats = (data.get("matchup_stats", {}) as Dictionary).duplicate(true)
	matchup_reference = (data.get("matchup_reference", {}) as Dictionary).duplicate(true)
	rival_stats = (data.get("rival_stats", {}) as Dictionary).duplicate(true)
	rival_reference = (data.get("rival_reference", {}) as Dictionary).duplicate(true)
	curriculum = saved_curriculum
	curriculum_sum = saved_sum
	curriculum_count = saved_count
	threshold = clampf(saved_threshold, 0.25, 4.0)
	mutation_scale = clampf(saved_scale, 0.85, 2.5)
	generation_best = saved_best
	stagnation = maxi(0, Value.integer(data.get("stagnation", 0)))
	species_count = maxi(0, Value.integer(data.get("species_count", 0)))
	population.assign(saved.duplicate(true))
	champion = saved_champion.duplicate(true)
	champion_score = Value.number(data["champion_score"])
	generation = Value.integer(data["generation"])
	cursor = saved_cursor
	marks = (data["marks"] as Dictionary).duplicate(true)
	splits = (data["splits"] as Dictionary).duplicate(true)
	ranks = saved_ranks
	next_node = Value.integer(data["next_node"])
	next_mark = Value.integer(data["next_mark"])
	rng.seed = Value.integer(data["seed"])
	rng.state = Value.integer(data["rng_state"])
	archive.assign(saved_archive.duplicate(true))
	style_map = saved_map.duplicate(true)
	character_archive = saved_characters.duplicate(true)
	recovery_count = maxi(0, Value.integer(data.get("recovery_count", 0)))
	pending_trials.assign((saved_trials as Array).duplicate(true))
	novelty_history.assign((saved_history as Array).duplicate(true))
	combo_bank = (saved_bank as Dictionary).duplicate(true)
	difficulty_stats = (data.get("difficulty_stats", {}) as Dictionary).duplicate(true)
	difficulty_reference = (data.get("difficulty_reference", {}) as Dictionary).duplicate(true)
	# Revision 6 resumes exactly at the previous cursor/trial. New traits evolve in offspring.
	if revision < 6:
		# Reevaluate structures without erasing learned weights. Keep the frozen
		# champion unchanged for play and seed small new links in the training
		# population. Old checkpoints with a full graph can acquire links later.
		if revision < 2 and not champion.is_empty():
			population[0] = champion.duplicate(true)
		for genome: Dictionary in population:
			genome["score"] = 0.0
			genome.erase("objectives")
			genome.erase("descriptor")
			genome.erase("combo_candidates")
			genome.erase("elo_next")
			if not genome.has("reward_mix"):
				genome["reward_mix"] = 0.75
			if not _has_context(genome):
				_seed_context(genome)
			_seed_history(genome)
			if not has_movement_edges(genome):
				_seed_movement(genome)
		for genome in archive:
			genome["score"] = -1.0e20
		for donor: Dictionary in character_archive.values():
			donor["score"] = -1.0e20
		pending_trials.clear()
		curriculum_sum = 0.0
		curriculum_count = 0
		cursor = 0
		champion_score = -1.0e20
		generation_best = -1.0e20
		stagnation = 0
		mutation_scale = 1.0
	return true
