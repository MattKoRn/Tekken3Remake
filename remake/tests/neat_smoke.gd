extends SceneTree
## Standalone smoke test: godot --headless --path remake --script res://tests/neat_smoke.gd
const Population = preload("res://core/ai/neat_population.gd")
const Value = preload("res://core/ai/neat_value.gd")
const Trial = preload("res://core/ai/neat_trial.gd")
const FighterContext = preload("res://core/ai/neat_fighter_context.gd")
const OpponentModel = preload("res://core/ai/neat_opponent_model.gd")
const FighterSelector = preload("res://core/ai/neat_fighter_selector.gd")
const Arcade = preload("res://app/neat_arcade.gd")
const Opponent = preload("res://app/neat_opponent.gd")
const RealtimeClock = preload("res://app/neat_realtime_clock.gd")
var failures := 0

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("NEAT FAIL: " + message)

func _initialize() -> void:
	# Autoload names are registered after the standalone SceneTree script compiles.
	# Load the game scripts only after startup, without constructing the game.
	_run.call_deferred()

func _run() -> void:
	var game_script := load("res://app/game.gd") as GDScript
	check(game_script != null and game_script.can_instantiate(), "game entry point compiles with autoloads")
	var dev_options := load("res://app/dev_options.gd") as GDScript
	check(dev_options != null and dev_options.can_instantiate(), "developer options compile with autoloads")
	var headless := load("res://app/neat_headless.gd") as GDScript
	check(headless != null and headless.can_instantiate(), "headless entry point compiles")
	var arcade_headless := load("res://app/neat_arcade_headless.gd") as GDScript
	check(arcade_headless != null and arcade_headless.can_instantiate(), "headless Arcade entry point compiles")
	var health_script := load("res://app/neat_checkpoint_health.gd") as GDScript
	check(health_script != null and health_script.can_instantiate(), "read-only checkpoint inspector compiles")
	check(RealtimeClock.remaining_usec(-1, 0) == 0, "first step can run immediately")
	check(RealtimeClock.remaining_usec(100000, 100000) == 16667, "normal speed frame interval")
	check(RealtimeClock.remaining_usec(100000, 110000) == 6667, "wait remaining frame time")
	check(RealtimeClock.remaining_usec(100000, 150000) == 0, "slow step does not require waiting")
	check(Value.integer(9223372036854775807) == 9223372036854775807, "integer conversion preserves RNG precision")
	check(Value.integer("invalid", -1) == -1, "invalid integer rejected")
	check(Value.number(2) == 2.0 and Value.number(0.25) == 0.25, "typed float conversion")
	check(is_nan(Value.number("invalid", NAN)), "invalid number rejected")
	check(Value.flag(true) and not Value.flag("true"), "strict boolean conversion")
	_check_save_migration()
	_check_controller()
	_check_balance_events()
	_check_corrupt_checkpoints()
	_check_pending_recovery()
	_check_polish()
	_check_locomotion()
	_check_per_fighter_brains()
	_check_arcade_curriculum()
	_check_trial_evolution()
	_check_fighter_context()
	_check_advanced_neat()
	_check_revision_five()
	_check_revision_six()
	_check_revision_seven()
	_check_fighter_selection_learning()
	var a := Population.new(12345)
	var b := Population.new(12345)
	var input := PackedFloat32Array()
	input.resize(Population.INPUTS)
	input[0] = 1.0
	input[8] = 1.0
	check(a.evaluate(a.current(), input) == b.evaluate(b.current(), input), "same seed yields same outputs")
	check(a.evaluate(a.current(), input).size() == Population.OUTPUTS, "output count")
	check(Opponent.ACTIONS.size() + 1 == Population.OUTPUTS, "action and duration outputs")
	var recurrent := {"edges": {0: [8, Population.INPUTS, 0.5, true], 1: [Population.INPUTS, Population.INPUTS, 0.8, true]}}
	var memory: Dictionary = {}
	var first := a.evaluate(recurrent, input, memory)
	var second := a.evaluate(recurrent, input, memory)
	check(second[0] > first[0], "recurrent feedback affects next decision")
	memory.clear()
	check(a.evaluate(recurrent, input, memory) == first, "memory reset restores first decision")
	for generation_index in 8:
		var count := a.population.size()
		for i in count:
			var score := float(i % Population.SIZE) - 12.0
			a.record(score)
			b.record(score)
	check(a.generation == 8 and a.cursor == 0, "generation and cursor")
	check(a.champion_score == 11.0, "champion preserves best fitness")
	check(a.snapshot() == b.snapshot(), "deterministic evolution")
	check(a.next_node > Population.FIRST_HIDDEN, "node splitting occurred")
	check(a.population.size() > Population.SIZE and a.population.size() <= Population.MAX_SIZE, "stagnation expands population within bounds")
	check(a.mutation_scale > 1.0, "stagnation increases mutation")
	check(a.recovery_count > 0, "stagnation injects fresh and archived genomes")
	check(not a.archive.is_empty() and a.archive.size() <= Population.ARCHIVE_LIMIT, "bounded memory bank")
	var extended := PackedFloat32Array()
	extended.resize(Population.FEATURE_COUNT)
	extended[Population.INPUTS] = 1.0
	var predictive := {"edges": {0: [Population.EXTRA_INPUT_BASE, Population.INPUTS, 1.0, true]}}
	check(a.evaluate(predictive, extended)[0] > 0.7, "new predictive input reaches network")
	check(a.evaluate(predictive, input)[0] == 0.0, "legacy observations remain compatible")
	var transfer := Population.new(123)
	transfer.record(10.0, 1)
	transfer.record(12.0, 2)
	check(transfer.character_archive.size() == 2, "character-specific donors retained")
	var donor: Dictionary = transfer.character_archive[1] as Dictionary
	var inherited := transfer._transfer(transfer.current(), donor)
	check((inherited["edges"] as Dictionary).size() <= Population.MAX_EDGES, "transfer respects edge limit")
	var resumed := Population.new(1)
	check(resumed.restore(transfer.snapshot()), "character archive restores")
	check(resumed.snapshot() == transfer.snapshot(), "character archive and RNG round trip")
	var legacy := transfer.snapshot().duplicate(true)
	legacy.erase("revision")
	legacy.erase("archive")
	legacy.erase("character_archive")
	for i in Population.EXTRA_INPUTS:
		(legacy["ranks"] as Dictionary).erase(Population.EXTRA_INPUT_BASE + i)
	var old_genome := {"edges": {0: [8, Population.INPUTS, 0.5, true]}, "score": 10.0}
	var old_population: Array = []
	for i in Population.SIZE:
		old_population.append(old_genome.duplicate(true))
	legacy["population"] = old_population
	legacy["champion"] = old_genome.duplicate(true)
	check(resumed.restore(legacy), "old checkpoint migrates")
	check(resumed.cursor == 0 and (resumed.best()["edges"] as Dictionary) == (old_genome["edges"] as Dictionary), "old champion preserved and reevaluated")
	var c := Population.new(987)
	# Round trip through Godot's local, object-free binary format.
	var serialized := var_to_bytes(a.snapshot())
	var restored: Variant = bytes_to_var(serialized)
	check(restored is Dictionary, "checkpoint decoded")
	if restored is Dictionary:
		check(c.restore(restored as Dictionary), "checkpoint restored")
		check(a.snapshot() == c.snapshot(), "checkpoint preserves population and RNG")
		check(a.evaluate(a.best(), input) == c.evaluate(c.best(), input), "champion inference survives reload")
		for i in a.population.size():
			a.record(float(i))
			c.record(float(i))
		check(a.snapshot() == c.snapshot(), "resumed evolution is deterministic")
	check(not c.restore({}), "invalid checkpoint rejected")
	var malformed := a.snapshot().duplicate(true)
	malformed["cursor"] = "bad"
	check(not c.restore(malformed), "non-numeric checkpoint cursor rejected")
	for g in a.population:
		var output := a.evaluate(g, input)
		for value in output:
			check(is_finite(value) and absf(value) <= 1.0, "finite bounded activation")
	_check_roulette()
	var arcade := Arcade.new(42, false)
	check(arcade.agent.side == 0 and arcade.agent.training, "Arcade uses NEAT on player one")
	var initial := arcade.agent.arcade_difficulty
	for i in 20:
		arcade.agent.record_arcade_result(1.0)
	check(arcade.agent.arcade_difficulty > initial, "winning increases COM difficulty")
	var high := arcade.agent.arcade_difficulty
	for i in 40:
		arcade.agent.record_arcade_result(0.0)
	check(arcade.agent.arcade_difficulty < high, "losing reduces COM difficulty")
	check(arcade.agent.arcade_matches == 60, "curriculum counts results")
	check(Arcade.com_parameters(-1.0, -9) == Vector2i(0, 0), "COM minimum bounds")
	check(Arcade.com_parameters(2.0, 100) == Vector2i(2, 9), "COM maximum bounds")
	var streak := 0
	for i in Arcade.MAX_CONSECUTIVE_LOSSES - 1:
		streak = Arcade.next_consecutive_losses(streak, false)
		check(not Arcade.should_restart_run(streak), "defeats below anti-stuck limit continue current stage")
	streak = Arcade.next_consecutive_losses(streak, false)
	check(Arcade.should_restart_run(streak), "reaching consecutive defeat limit triggers new Arcade run")
	check(Arcade.next_consecutive_losses(streak, true) == 0 and not Arcade.should_restart_run(0), "victory resets consecutive defeat streak")
	if failures == 0:
		print("NEAT smoke checks passed")
	quit(0 if failures == 0 else 1)

## Synthetic state: exercises the real controller without converted game assets.
func _check_arcade_curriculum() -> void:
	var agent := Opponent.new(true, 42, false)
	check(is_equal_approx(agent.initial_arcade_difficulty(), 0.15), "fresh Arcade curriculum")
	agent.engine.champion = agent.engine.current().duplicate(true)
	agent.engine.champion_score = 200.0
	check(is_equal_approx(agent.initial_arcade_difficulty(), 0.35), "legacy champion seeds Arcade curriculum")
	agent.arcade_matches = 1
	agent.arcade_difficulty = 0.6
	check(is_equal_approx(agent.initial_arcade_difficulty(), 0.6), "existing Arcade curriculum retained")
	check(is_equal_approx(Population.smooth_difficulty(0.6, 0.53, 0.5, 0.1, 0.03), 0.6), "difficulty deadband prevents jitter")
	check(is_equal_approx(Population.smooth_difficulty(0.6, 1.0, 0.5, 0.1, 0.03), 0.63), "difficulty increase is bounded")
	check(is_equal_approx(Population.smooth_difficulty(0.6, 0.0, 0.5, 0.1, 0.03), 0.57), "difficulty decrease is bounded")

func _check_controller() -> void:
	var agent := Opponent.new(true, 42, false)
	var fight := FightState.new(FightTables.new(), RuleSet.original())
	fight.round_state = RoundState.FIGHT
	fight.fighter_distance = 1000
	fight.fighters[1].screen_x = 100
	fight.fighters[0].screen_x = 200
	for fighter in fight.fighters:
		fighter.health_max = 1000
		fighter.health = 1000
	# Select forward, neutral, forward, with two frames per phase.
	var genome := agent.engine.current()
	genome["edges"] = {
		0: [8, Population.INPUTS + 25, 5.0, true],
		1: [8, Population.INPUTS + Opponent.ACTIONS.size(), -5.0, true]}
	agent.begin_match()
	check(agent.pad(fight) == PadState.RIGHT, "dash first phase")
	check(agent.pad(fight) == PadState.RIGHT, "dash held phase")
	check(agent.pad(fight) == 0, "dash neutral phase")
	check(agent.pad(fight) == 0, "dash neutral held")
	check(agent.pad(fight) == PadState.RIGHT, "dash second press")
	fight.rounds_played += 1
	fight.fighters[1].screen_x = 200
	fight.fighters[0].screen_x = 100
	check(agent.pad(fight) == PadState.LEFT, "round resets macro; relative direction flips")
	fight.fighters[0].health = 900
	fight.fighters[0].counter_hit = 1
	fight.fight_clock += 1
	agent.observe(fight)
	check(agent.score > 12.0, "damage and counter-hit rewarded")
	var counter_events := agent._counter_events
	agent.pad(fight)
	fight.fighters[0].health = 850
	fight.fight_clock += 1
	agent.observe(fight)
	check(agent._counter_events == counter_events, "same observed attack cannot farm counter-hit events")
	agent._passive_frames = 120
	var baseline := agent.match_fitness(fight)
	agent._passive_frames = 10000
	check(is_equal_approx(baseline - agent.match_fitness(fight), 12.0), "passive penalty is bounded")

func _check_save_migration() -> void:
	var base := OS.get_user_data_dir().path_join("neat_migration_test_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var old := base.path_join("old")
	var target := base.path_join("documents")
	check(DirAccess.make_dir_recursive_absolute(old) == OK, "migration fixture directory")
	var legacy := old.path_join(Opponent.SAVE_NAME)
	var file := FileAccess.open(legacy, FileAccess.WRITE)
	if file == null:
		check(false, "migration fixture file")
		return
	file.store_string("legacy fixture")
	file.close()
	check(Opponent.migrate_saves(target, old), "legacy migration")
	var migrated := target.path_join(Opponent.SAVE_NAME)
	check(FileAccess.get_file_as_string(migrated) == "legacy fixture", "checkpoint copied to new directory")
	check(FileAccess.file_exists(legacy), "original retained")
	DirAccess.remove_absolute(migrated)
	check(Opponent.migrate_saves(target, old), "migration is idempotent")
	check(not FileAccess.file_exists(migrated), "intentional reset does not resurrect old save")
	DirAccess.remove_absolute(target.path_join(".neat_migrated"))
	DirAccess.remove_absolute(legacy)
	DirAccess.remove_absolute(target)
	DirAccess.remove_absolute(old)
	DirAccess.remove_absolute(base)

## Test the uniform roster sampler without loading converted game assets.
func _check_roulette() -> void:
	check(Arcade.SELECT_FRAMES == 300, "five-second character roulette at 60 Hz")
	var random := RandomNumberGenerator.new()
	random.seed = 9876
	var keys := PackedInt32Array([0, 1, 2, 2, CharacterSelect.NO_CELL, -1])
	var seen := PackedInt32Array([0, 0, 0])
	for i in 1200:
		var cell := Arcade.pick_cell(keys, -1, random)
		if cell < 0 or cell > 2:
			check(false, "roulette selects only distinct valid fighters")
			return
		seen[cell] += 1
	for count in seen:
		check(count > 300 and count < 500, "roster draws are approximately uniform")
	for i in 50:
		var cell := Arcade.pick_cell(keys, 1, random)
		check(cell == 0 or cell == 2, "reselection excludes previous fighter")
	check(Arcade.pick_cell(PackedInt32Array([1]), 1, random) == 0, "one-fighter fallback")
	check(Arcade.pick_cell(PackedInt32Array([CharacterSelect.NO_CELL]), -1, random) == -1, "empty roster fallback")

func _check_trial_evolution() -> void:
	var p := Population.new(17)
	var descriptor := PackedFloat32Array()
	descriptor.resize(Trial.ACTIONS)
	descriptor[5] = 1.0
	var report := {"score": 20.0, "character": 1, "group": 1, "level": 0,
		"descriptor": descriptor, "objectives": PackedFloat32Array([0.5, 0.5, 0.5]),
		"combos": [{"actions": PackedInt32Array([5, 6]), "damage": 0.25}]}
	check(p.record_trial(report) and p.cursor == 0 and p.pending_trials.size() == 1, "first match does not advance genome")
	var restored := Population.new(18)
	check(restored.restore(p.snapshot()), "partial evaluation reload")
	check(restored.snapshot() == p.snapshot(), "partial evaluation round trip")
	for i in 2:
		check(p.record_trial(report) and restored.record_trial(report), "trial accepted")
	check(p.cursor == 1 and p.pending_trials.is_empty(), "three matches advance one genome")
	check(p.snapshot() == restored.snapshot(), "partial resume deterministic")
	check(absf(Value.number(p.population[0]["score"]) - 32.5) < 0.001, "mean fitness plus objective weights")
	check(not p.record_trial({"score": NAN}), "invalid report rejected")
	var other := descriptor.duplicate()
	other[5] = 0.0
	other[6] = 1.0
	check(Trial.novelty(other, [descriptor]) > 0.99, "different actions are novel")
	check(Trial.novelty(descriptor, [descriptor]) == 0.0, "duplicate behavior not novel")
	check(Trial.correction({}, 2, 9) > Trial.correction({}, 0, 0), "hard CPU receives larger initial adjustment")
	var stats := {10: [100, 80.0], 19: [100, 20.0]}
	check(Trial.correction(stats, 1, 9) > 0.0 and Trial.correction(stats, 1, 0) < 0.0, "empirical difficulty correction")
	var remaining := (p.population.size() - p.cursor) * Trial.MATCHES
	for i in remaining:
		p.record_trial(report)
	check(p.generation == 1 and p.cursor == 0, "multi-match generation completes")
	check(p.combo_hint(1, 5) == 6, "confirmed combo retained at generation boundary")
	check(not p.novelty_history.is_empty(), "novelty archive retained")
	check(not p.difficulty_reference.is_empty(), "difficulty reference frozen")
	check(restored.restore(p.snapshot()) and restored.snapshot() == p.snapshot(), "behavior archives and difficulty stats round trip")
	var pruned := {"edges": {0: [8, Population.INPUTS, 0.5, true],
		1: [8, Population.INPUTS + 1, 0.0, true],
		2: [8, Population.INPUTS + 2, 1.0, false],
		3: [Population.INPUTS, Population.INPUTS, 0.3, true]}}
	var input := PackedFloat32Array()
	input.resize(Population.INPUTS)
	input[8] = 1.0
	var before: Dictionary = {}
	var after: Dictionary = {}
	var copy := pruned.duplicate(true)
	p._prune(copy)
	check((copy["edges"] as Dictionary).size() == 2, "zero/disabled connections pruned")
	for i in 4:
		check(p.evaluate(pruned, input, before) == p.evaluate(copy, input, after), "pruning preserves recurrent outputs")

## The same genome must be able to produce different decisions from identity
## and actual move data, while legacy inputs retain their numerical meaning.
func _check_fighter_context() -> void:
	var own := FighterState.new()
	var enemy := FighterState.new()
	own.char_id = Character.PAUL
	own.bank_type = BankType.PAUL
	enemy.char_id = Character.JIN
	enemy.bank_type = BankType.JIN
	var base := PackedFloat32Array()
	base.resize(Population.LEGACY_FEATURE_COUNT)
	base[8] = 1.0
	var features := FighterContext.append_to(base, own, enemy)
	check(features.size() == Population.FEATURE_COUNT and Population.PREVIOUS_FEATURE_COUNT == 220 and Population.REV4_FEATURE_COUNT == 232 and Population.FEATURE_COUNT == 240, "fighter context feature count")
	var start := Population.LEGACY_FEATURE_COUNT
	check(features[start + Character.PAUL] == 1.0 and features[start + Character.KING] == 0.0, "own identity is one-hot")
	check(features[start + Population.CONTEXT_PER_FIGHTER + Character.JIN] == 1.0, "opponent identity independent")
	var p := Population.new(123)
	var genome := {"edges": {0: [Population.CONTEXT_BASE + Character.PAUL, Population.INPUTS, 1.0, true],
		1: [Population.CONTEXT_BASE + Character.KING, Population.INPUTS, -1.0, true],
		2: [Population.CONTEXT_BASE + Population.CONTEXT_PER_FIGHTER + Character.JIN, Population.INPUTS + 1, 1.0, true]}}
	var paul := p.evaluate(genome, features)
	own.char_id = Character.KING
	own.bank_type = BankType.KING
	var king := p.evaluate(genome, FighterContext.append_to(base, own, enemy))
	check(paul[0] > 0.7 and king[0] < -0.7 and paul[1] == king[1], "one shared genome distinguishes fighters")
	enemy.char_id = Character.NINA
	check(p.evaluate(genome, FighterContext.append_to(base, own, enemy))[1] == 0.0, "same genome distinguishes opponent")
	own.char_id = Character.MOKUJIN
	own.bank_type = BankType.PAUL
	var borrowed := FighterContext.encode(own)
	own.bank_type = BankType.KING
	var copied := FighterContext.encode(own)
	check(borrowed[Character.MOKUJIN] == 1.0 and copied[Character.MOKUJIN] == 1.0, "Mokujin selected identity retained")
	check(borrowed[Population.CONTEXT_CHARACTER_COUNT + BankType.PAUL] == 1.0 and copied[Population.CONTEXT_CHARACTER_COUNT + BankType.KING] == 1.0, "Mokujin actual move bank distinguished")
	var row := MoveRow.new()
	row.index = 3
	row.attack = 1
	row.length = 40
	row.active_first = 12
	row.active_last = 16
	row.damage_word = 25
	own.root_move = row
	own.cur_slot = 2
	own.move_frame = 5
	var first := FighterContext.encode(own)
	var slot_offset := Population.CONTEXT_CHARACTER_COUNT + Population.CONTEXT_BANK_COUNT
	var row_offset := slot_offset + Population.CONTEXT_SLOT_BITS
	var trait_offset := row_offset + Population.CONTEXT_ROW_BITS
	check(first[slot_offset + 1] == 1.0 and first[row_offset] == 1.0 and first[row_offset + 1] == 1.0, "exact discrete slot and row bits")
	check(first[trait_offset] == 1.0 and absf(first[trait_offset + 2] - 0.25) < 0.001, "actual move damage feature")
	var move_genome := {"edges": {0: [Population.CONTEXT_BASE + row_offset, Population.INPUTS, 1.0, true]}}
	var first_output := p.evaluate(move_genome, FighterContext.append_to(base, own, enemy))[0]
	row.index = 4
	own.cur_slot = 4
	own.move_frame = 15
	var second := FighterContext.encode(own)
	check(first != second and second[trait_offset + 8] == 0.0, "move identity and timing update")
	check(first_output > 0.7 and p.evaluate(move_genome, FighterContext.append_to(base, own, enemy))[0] == 0.0, "same neural weights distinguish executed moves")
	var legacy_genome := {"edges": {0: [8, Population.INPUTS, 1.0, true]}}
	check(p.evaluate(legacy_genome, base) == p.evaluate(legacy_genome, FighterContext.append_to(base, own, enemy)), "42-input policy stays compatible")
	# Revision-2 checkpoint fixture: old graph only, no new input ranks.
	var previous := p.snapshot().duplicate(true)
	previous["revision"] = 2
	var old_population: Array[Dictionary] = []
	for i in Population.SIZE:
		old_population.append({"edges": {0: [8, Population.INPUTS, 0.5, true]}, "score": 1.0})
	previous["population"] = old_population
	previous["champion"] = old_population[0].duplicate(true)
	for i in Population.CONTEXT_FEATURES:
		(previous["ranks"] as Dictionary).erase(Population.CONTEXT_BASE + i)
	var restored := Population.new(456)
	check(restored.restore(previous), "revision-2 checkpoint migrates")
	check((restored.best()["edges"] as Dictionary) == (old_population[0]["edges"] as Dictionary), "previous frozen champion unchanged")
	check(restored._has_context(restored.current()), "training population receives new context links")
	check(((restored.current()["edges"] as Dictionary)[0] as Array) == ((old_population[0]["edges"] as Dictionary)[0] as Array), "original connection weight retained")
	var again := Population.new(789)
	check(again.restore(restored.snapshot()) and again.snapshot() == restored.snapshot(), "new context persists in one checkpoint")

func _check_advanced_neat() -> void:
	var p := Population.new(912)
	check(p.peer_for(0).is_empty(), "CPU anchor has no neural peer")
	var peer := p.peer_for(1)
	var peer_edges: Dictionary = peer.get("edges", {}) as Dictionary
	var current_edges: Dictionary = p.current()["edges"] as Dictionary
	check(not peer.is_empty() and peer_edges != current_edges, "self-play chooses a different genome")
	var stable := p.peer_for(1)
	p.champion = p.current().duplicate(true)
	check(p.peer_for(1) == stable, "peer choice independent of changing champion")
	peer_edges.clear()
	check(not (p.peer_for(1)["edges"] as Dictionary).is_empty(), "peer graph is isolated")
	var own := FighterState.new()
	var enemy := FighterState.new()
	var base := PackedFloat32Array()
	base.resize(Population.LEGACY_FEATURE_COUNT)
	var history := PackedFloat32Array([0.75])
	var features := FighterContext.append_to(base, own, enemy, history)
	var g := {"edges": {0: [Population.HISTORY_BASE, Population.INPUTS, 1.0, true]}}
	check(p.evaluate(g, features)[0] > 0.6, "new temporal input drives network")
	check(p.evaluate(g, features.slice(0, Population.PREVIOUS_FEATURE_COUNT))[0] == 0.0, "220-input policy ABI accepted")
	var a := PackedFloat32Array()
	a.resize(Trial.DESCRIPTOR_SIZE)
	var b := a.duplicate()
	b[Trial.ACTIONS] = 1.0
	check(Trial.descriptor_valid(a) and Trial.distance(a, b) > 0.0, "same action counts can have distinct combat styles")
	var combo := {"actions": PackedInt32Array([5, 6, 5, 7, 8]), "damage": 0.8}
	check(Trial.combo_valid(combo), "five-decision hit chain is valid")
	check(not Trial.combo_valid({"actions": PackedInt32Array([5, 6, 7, 8, 9, 10]), "damage": 1.0}), "chain length bounded")
	check((Opponent.ACTIONS[28] as Array).size() == 1 and (Opponent.ACTIONS[29] as Array).size() == 1, "attack macros removed")
	var report := {"score": 30.0, "character": 0, "group": 0, "level": 0, "descriptor": a, "objectives": PackedFloat32Array([0.5, 0.5, 0.5]), "combos": [], "outcome": 1.0}
	var start := p.curriculum
	for i in p.population.size() * Trial.MATCHES:
		var r := report.duplicate(true)
		r["peer"] = i % Trial.MATCHES != 0
		check(p.record_trial(r), "mixed curriculum trial accepted")
	check(p.curriculum > start and p.curriculum_count == 0, "CPU wins increase curriculum only at generation boundary")
	check(not p.archive.is_empty(), "historical archive populated")
	if not p.archive.is_empty():
		var historical_peer: Dictionary = p.archive[p.generation % p.archive.size()]
		check(p.peer_for(2) == historical_peer, "historical peer sampled")
	var resumed := Population.new(7)
	check(resumed.restore(p.snapshot()) and resumed.snapshot() == p.snapshot(), "advanced state round trip")

func _check_revision_five() -> void:
	var p := Population.new(55)
	var input := PackedFloat32Array()
	input.resize(Population.INPUTS)
	input[8] = 1.0
	var g := {"edges": {0: [8, Population.INPUTS, 0.5, true]}, "score": 0.0, "plasticity": 0.08}
	var copy := g.duplicate(true)
	var memory: Dictionary = {}
	var first := p.evaluate(g, input, memory)
	var second := p.evaluate(g, input, memory)
	check(second[0] > first[0], "Hebbian plasticity adapts within a match")
	check(g == copy and p.evaluate(g, input) == first, "plasticity does not alter genome or another controller")
	memory.clear()
	check(p.evaluate(g, input, memory) == first, "plastic traces reset")
	var hidden := Population.FIRST_HIDDEN
	p.ranks[hidden] = 0.5
	var gated := {"edges": {0: [8, hidden, 1.0, true], 1: [hidden, Population.INPUTS, 1.0, true]}, "score": 0.0, "retention": 0.8}
	memory.clear()
	p.evaluate(gated, input, memory)
	input[8] = 0.0
	check(p.evaluate(gated, input, memory)[0] > 0.0, "gated hidden node remembers prior evidence")
	memory.clear()
	check(p.evaluate(gated, input, memory)[0] == 0.0, "gated memory resets")
	var child := p._offspring_seed(gated)
	check(Value.number(child["retention"]) == 0.8, "memory gene inherited")
	var bad := p.snapshot().duplicate(true)
	(bad["population"] as Array)[0]["plasticity"] = 1.0
	check(not p.restore(bad), "unbounded plasticity checkpoint rejected")
	var legacy := p.snapshot().duplicate(true)
	legacy["revision"] = 4
	var restored := Population.new(2)
	check(restored.restore(legacy), "revision four checkpoint migrates")
	p.cursor = 2
	var anchor := p.peer_for(1)
	p.cursor = 3
	check(p.peer_for(1) == anchor, "common peer anchor across non-anchor genomes")
	var history := PackedFloat32Array()
	history.resize(Population.FEATURE_COUNT)
	history[Population.REV4_FEATURE_COUNT] = 1.0
	var pattern := {"edges": {0: [Population.HISTORY_BASE + Population.OLD_HISTORY_INPUTS, Population.INPUTS, 1.0, true]}}
	check(p.evaluate(pattern, history)[0] > 0.7, "opponent pattern input drives decision")
	check(p.evaluate(pattern, history.slice(0, Population.REV4_FEATURE_COUNT))[0] == 0.0, "revision four input ABI accepted")

func _check_revision_six() -> void:
	var p := Population.new(71)
	var input := PackedFloat32Array()
	input.resize(Population.INPUTS)
	input[8] = 1.0
	var g := {"edges": {0: [8, Population.INPUTS, 0.5, true, 0.08], 1: [8, Population.INPUTS + 1, 0.5, true, -0.08]}, "score": 0.0, "reward_mix": 1.0}
	var memory: Dictionary = {}
	var first := p.evaluate(g, input, memory)
	var second := p.evaluate(g, input, memory, 1.0)
	check(second[0] > first[0] and second[1] < first[1], "opposite per-edge rates respond independently to reward")
	memory.clear()
	p.evaluate(g, input, memory)
	var punished := p.evaluate(g, input, memory, -1.0)
	check(punished[0] < first[0], "negative reward reverses adaptation")
	check(p.evaluate(g, input) == first, "controller traces do not leak")
	var node := Population.FIRST_HIDDEN
	p.ranks[node] = 0.5
	var modulated := {"edges": {0: [8, node, 2.0, true, 0.0], 1: [8, Population.INPUTS, 0.5, true, 0.08]}, "score": 0.0, "reward_mix": 1.0, "node_genes": {node: [2, 0.0, 1.0, 1.0]}}
	memory.clear()
	p.evaluate(modulated, input, memory)
	p.evaluate(modulated, input, memory)
	var eligibility: Dictionary = memory["eligibility"]
	check(Value.number(eligibility["8:32"]) > 0.06, "hidden modulator amplifies learning")
	p._prune(modulated)
	check((modulated["edges"] as Dictionary).has(0), "pruning preserves implicit modulation path")
	var inherited := p._offspring_seed(modulated)
	check((inherited["node_genes"] as Dictionary) == (modulated["node_genes"] as Dictionary), "node genes inherited by elite")
	var crossed := p._cross(g, g)
	check(Value.number(((crossed["edges"] as Dictionary)[0] as Array)[4]) == 0.08, "per-edge rate inherited by crossover")
	check(Population.activate(2, 2.0) == 1.0 and Population.activate(1, 2.0) < 1.0, "distinct bounded activation functions")
	check(Population.phase_frames({"tempo": -1.0}, -1.0) == 1 and Population.phase_frames({"tempo": 1.0}, 1.0) == 12, "evolvable phase limits")
	check(Population.elo_update(1000.0, 1000.0, 1.0) == 1012.0 and Population.elo_update(1000.0, 1000.0, 0.0) == 988.0, "Elo win/loss update")
	var behavior := PackedFloat32Array()
	behavior.resize(Trial.DESCRIPTOR_SIZE)
	var exemplar := p.current().duplicate(true)
	exemplar["descriptor"] = behavior
	exemplar["score"] = 10.0
	p._map_remember(exemplar)
	exemplar["score"] = 5.0
	p._map_remember(exemplar)
	check(p.style_map.size() == 1 and Value.number((p.style_map[0] as Dictionary)["score"]) == 10.0, "MAP cell retains better exemplar")
	var restored := Population.new(8)
	check(restored.restore(p.snapshot()) and restored.snapshot() == p.snapshot(), "revision six archive persists")
	var pairs: Dictionary = {}
	for generation_index in 140:
		for trial_index in Trial.MATCHES:
			var pair := Trial.benchmark_pair(17, generation_index, trial_index)
			check(pair.x != pair.y and pair.x >= 0 and pair.x < Trial.ROSTER_SIZE and pair.y >= 0 and pair.y < Trial.ROSTER_SIZE, "valid full-roster pair")
			pairs[pair] = true
	check(pairs.size() == 420, "every ordered non-mirror roster pairing covered")
	var report := {"score": 20.0, "character": 1, "group": 1, "level": 0, "descriptor": behavior, "objectives": PackedFloat32Array([0.5, 0.5, 0.5]), "combos": [], "outcome": 1.0, "peer": true, "peer_elo": 1000.0}
	check(p.record_trial(report), "rated neural peer trial accepted")
	check(Population.rating(p.current()) == 1000.0 and Value.number(p.current()["elo_next"]) == 1012.0, "rating frozen during generation")
	check(restored.restore(p.snapshot()) and restored.snapshot() == p.snapshot(), "partial Elo checkpoint persists")
	var malformed := p.snapshot().duplicate(true)
	var bad_genome: Dictionary = (malformed["population"] as Array)[0]
	var bad_edges: Dictionary = bad_genome["edges"]
	var bad_edge: Array = bad_edges.values()[0]
	bad_edge[4] = 1.0
	check(not restored.restore(malformed), "invalid per-edge plasticity rejected")

func _check_revision_seven() -> void:
	var p := Population.new(700)
	check(Population.EXTENDED_FEATURE_COUNT == 252 and p.edge_budget == 384, "append-only predictive ABI and initial budget")
	var model := OpponentModel.new()
	var untouched := OpponentModel.new()
	for i in 60:
		model.observe(false, false, false, 0, 0.2, 0.3, 30)
		model.observe(true, false, false, 1, 0.2, 0.3, 0)
		model.observe(false, true, false, 1, 0.2, 0.3, 10)
		model.observe(true, false, false, 2, 0.2, 0.3, 0)
	model.observe(false, false, false, 2, 0.2, 0.3, 30)
	var prediction := model.features()
	check(prediction[0] > 0.5 and prediction[5] > 0.8 and prediction[3] > 0.0, "predictor learns attack onset, motion and follow-up buckets")
	check(untouched.features()[0] == 0.0, "opponent model is controller local")
	untouched.observe(true, false, false, 1, 0.2, 0.0, 0)
	untouched.observe(true, false, false, 1, 0.2, 0.0, 0, true)
	check(untouched.transitions[9] > 0.0, "same-slot restart produces a transition")
	model.break_sequence()
	model.observe(false, false, false, 0, 0.2, 0.3, 30)
	check(model.features()[0] > 0.5, "learned tendencies survive round boundaries")
	model.reset()
	check(model.features()[0] == 0.0, "opponent model resets between matches")
	var features := PackedFloat32Array()
	features.resize(Population.EXTENDED_FEATURE_COUNT)
	features[Population.FEATURE_COUNT] = 1.0
	var predictive := {"edges": {0: [Population.PREDICTION_BASE, Population.INPUTS, 1.0, true]}}
	check(p.evaluate(predictive, features)[0] > 0.7, "prediction can drive an evolved edge")
	check(p.evaluate(predictive, features.slice(0, Population.FEATURE_COUNT))[0] == 0.0, "240-channel inference remains supported")
	var hidden := Population.FIRST_HIDDEN
	p.ranks[hidden] = 0.5
	var memory: Dictionary = {}
	var modular := {"edges": {0: [8, hidden, 1.0, true], 1: [hidden, Population.INPUTS, 1.0, true]},
		"score": 0.0, "module_mix": 0.8, "node_genes": {hidden: [0, 0.0, 1.0, 0.0, 0.95, 0, 0.8]}}
	features[8] = 1.0
	for i in 40:
		p.evaluate(modular, features, memory)
	var carry: Dictionary = memory["long_memory"]
	features[8] = 0.0
	check(p.evaluate(modular, features, {"long_memory": carry})[0] > 0.1, "slow neuron memory survives recurrent reset")
	check(p.evaluate(modular, features)[0] == 0.0, "slow memory isolated between controllers")
	var grouped := {"edges": {0: [8, hidden, 1.0, true]}, "score": 0.0, "module_mix": 1.0, "node_genes": {hidden: [0, 0.0, 1.0, 0.0, 0.0, 0, 0.0]}}
	features[8] = 1.0
	memory.clear()
	p.evaluate(grouped, features, memory)
	check(p.evaluate(grouped, features, memory)[0] > 0.5, "hidden module informs movement output")
	var attentive := {"edges": {0: [2, Population.INPUTS, 1.0, true]}, "node_genes": {Population.INPUTS: [0, 0.0, 1.0, 0.0, 0.0, -1, 1.0]}}
	features[2] = 1.0
	check(p.evaluate(attentive, features)[0] > tanh(1.0), "attention changes sensory influence")
	var parent := p.current().duplicate(true)
	parent["mutation_rate"] = 1.8
	parent["growth_rate"] = 0.6
	parent["weight_sigma"] = 1.3
	var child := p._cross(parent, parent)
	check(is_equal_approx(Value.number(child["growth_rate"]), 0.6) and is_equal_approx(Value.number(child["mutation_rate"]), 1.8), "adaptive mutation genes inherited")
	var ranked: Array[Dictionary] = [
		{"selection_metrics": PackedFloat32Array([1, 0, 1, 0, 1, 1])},
		{"selection_metrics": PackedFloat32Array([0, 1, 0, 1, 1, 1])},
		{"selection_metrics": PackedFloat32Array([0, 0, 0, 0, 0, 0])}]
	check(Trial.pareto_fronts(ranked) == PackedInt32Array([0, 0, 1]), "distinct nondominated specialists survive ranking")
	check(not Trial.dominates(PackedFloat32Array([1.0]), PackedFloat32Array()), "mismatched objective vectors rejected")
	var chain: Array[Dictionary] = [
		{"selection_metrics": PackedFloat32Array([0, 0, 0, 0, 0, 0])},
		{"selection_metrics": PackedFloat32Array([1, 1, 1, 1, 1, 1])},
		{"selection_metrics": PackedFloat32Array([0.5, 0.5, 0.5, 0.5, 0.5, 0.5])},
		{"selection_metrics": PackedFloat32Array([1, 1, 1, 1, 1, 1])}]
	check(Trial.pareto_fronts(chain) == PackedInt32Array([2, 0, 1, 0]), "Pareto sorting handles ties and multiple fronts")
	p.generation = 3
	p.matchup_reference = {1: [24, 0.0], 2: [24, 0.8]}
	check(p.scheduled_pair(0) == Vector2i(0, 1), "frozen curriculum prioritizes hard matchup")
	p.matchup_stats = {2: [24, 0.0]}
	check(p.scheduled_pair(0) == Vector2i(0, 1), "live observations cannot change the generation schedule")
	p.edge_budget = 448
	var restored := Population.new(701)
	check(restored.restore(p.snapshot()) and restored.snapshot() == p.snapshot(), "expanded budget and curriculum persist")
	var invalid := p.snapshot().duplicate(true)
	invalid["edge_budget"] = Population.MAX_EDGES + 1
	check(not restored.restore(invalid), "invalid budget rejected")
	var old := Population.new(702)
	for genome in old.population:
		var edges: Dictionary = genome["edges"]
		for key: Variant in edges.keys():
			var edge: Array = edges[key]
			if Value.integer(edge[0]) >= Population.PREDICTION_BASE:
				edges.erase(key)
	for i in Population.PREDICTION_INPUTS:
		old.ranks.erase(Population.PREDICTION_BASE + i)
	old.generation = 17
	old.cursor = 2
	old.champion = old.current().duplicate(true)
	old.champion_score = 42.0
	var report := {"score": 10.0, "character": 0, "group": 0, "level": 0, "descriptor": PackedFloat32Array(), "objectives": PackedFloat32Array([0.2, 0.3, 0.4]), "combos": [], "outcome": 0.5}
	var behavior := PackedFloat32Array()
	behavior.resize(Trial.ACTIONS)
	report["descriptor"] = behavior
	check(old.record_trial(report), "legacy partial trial fixture")
	var legacy := old.snapshot().duplicate(true)
	legacy["revision"] = 6
	for key: String in ["edge_budget", "matchup_stats", "matchup_reference", "rival_stats", "rival_reference"]:
		legacy.erase(key)
	check(restored.restore(legacy), "revision six imported")
	check(restored.generation == 17 and restored.cursor == 2 and restored.pending_trials == old.pending_trials and restored.champion == old.champion and restored.population == old.population and restored.rng.state == old.rng.state, "revision six generation, trials, RNG, weights and champion preserved")
	_check_revision_seven_file(legacy)

func _check_revision_seven_file(legacy: Dictionary) -> void:
	var directory := OS.get_user_data_dir().path_join("neat_rev7_test_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	check(DirAccess.make_dir_recursive_absolute(directory) == OK, "revision seven fixture directory")
	var old_path := directory.path_join(Opponent.SAVE_NAME)
	var file := FileAccess.open(old_path, FileAccess.WRITE)
	if file == null:
		check(false, "legacy checkpoint fixture")
		return
	file.store_var({"version": 2, "engine": legacy}, false)
	file.close()
	var before := FileAccess.get_file_as_bytes(old_path)
	var agent := Opponent.new(true, 123, false)
	agent.save_path = directory.path_join(Opponent.ACTIVE_SAVE_NAME)
	agent.persistent = true
	agent._load()
	check(agent.persistent and agent.engine.generation == 17, "legacy brain loaded read-only")
	agent._save()
	check(FileAccess.file_exists(agent.save_path) and FileAccess.get_file_as_bytes(old_path) == before, "new checkpoint saves without changing original bytes")
	DirAccess.remove_absolute(agent.save_path)
	DirAccess.remove_absolute(old_path)
	DirAccess.remove_absolute(directory)

func _check_fighter_selection_learning() -> void:
	var selector := FighterSelector.new()
	for i in 100:
		selector.observe(1, 4, 0.5, 1.0)
		selector.observe(2, 4, 0.5, 0.0)
	check(selector.predict(1, 4, 0.5) > selector.predict(2, 4, 0.5), "selection head learns a winning counter")
	for i in 100:
		selector.observe(1, 5, 0.5, 0.0)
		selector.observe(2, 5, 0.5, 1.0)
	check(selector.predict(1, 4, 0.5) > selector.predict(2, 4, 0.5) and selector.predict(2, 5, 0.5) > selector.predict(1, 5, 0.5), "different enemies have different counters")
	var random := RandomNumberGenerator.new()
	random.seed = 522
	var first := 0
	var second := 0
	for i in 500:
		var choice := selector.choose(PackedInt32Array([1, 2, 2, -1]), 4, 0.5, random)
		if choice == 1:
			first += 1
		elif choice == 2:
			second += 1
	check(first > 350 and second > 5 and first + second == 500, "best fighter favored but exploration continues")
	check(selector.choose(PackedInt32Array([2]), 4, 0.5, random) == 2, "only available fighter is always selected")
	check(selector.choose(PackedInt32Array(), 4, 0.5, random) == -1, "empty roster cannot select")
	for i in 400:
		selector.observe(1, 4, 0.5, 0.0)
		selector.observe(2, 4, 0.5, 1.0)
	check(selector.predict(2, 4, 0.5) > selector.predict(1, 4, 0.5), "old preference can reverse after effective sample count saturates")
	var restored := FighterSelector.new()
	check(restored.restore(selector.snapshot()) and restored.snapshot() == selector.snapshot(), "fighter selection weights and counts persist")
	var invalid := selector.snapshot()
	var bad_weights: PackedFloat32Array = invalid["weights"]
	bad_weights[0] = INF
	invalid["weights"] = bad_weights
	check(not restored.restore(invalid), "invalid neural weights rejected")
	_check_fighter_selection_checkpoint(selector)

func _check_fighter_selection_checkpoint(selector: FighterSelector) -> void:
	var directory := OS.get_user_data_dir().path_join("neat_selector_test_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	check(DirAccess.make_dir_recursive_absolute(directory) == OK, "fighter selector fixture directory")
	var previous_path := directory.path_join(Opponent.PREVIOUS_SAVE_NAME)
	var old := Population.new(47)
	old.generation = 10
	old.cursor = 3
	var file := FileAccess.open(previous_path, FileAccess.WRITE)
	if file == null:
		check(false, "previous brain fixture")
		return
	var raw := var_to_bytes({"version": 2, "engine": old.snapshot()})
	file.store_32(Opponent.CHECKPOINT_MAGIC_V10)
	file.store_32(raw.size())
	file.store_buffer(raw.compress(FileAccess.COMPRESSION_ZSTD))
	file.close()
	var bytes := FileAccess.get_file_as_bytes(previous_path)
	var agent := Opponent.new(true, 5, false)
	agent.save_path = directory.path_join(Opponent.ACTIVE_SAVE_NAME)
	agent.persistent = true
	agent._load()
	check(agent.persistent and agent.engine.snapshot() == old.snapshot(), "prior combat brain loaded intact")
	agent.fighter_selector = selector
	agent._save()
	check(FileAccess.get_file_as_bytes(previous_path) == bytes, "prior brain bytes unchanged")
	var compressed_file := FileAccess.open(agent.save_path, FileAccess.READ)
	if compressed_file == null:
		check(false, "compressed checkpoint exists")
	else:
		check(compressed_file.get_32() == Opponent.CHECKPOINT_MAGIC, "new checkpoint uses bounded compressed format")
		compressed_file.close()
	var loaded := Opponent.new(true, 8, false)
	loaded.save_path = agent.save_path
	loaded.persistent = true
	loaded._load()
	check(loaded.persistent and loaded.fighter_selector.snapshot() == selector.snapshot() and loaded.engine.snapshot() == old.snapshot(), "fighter selector and combat brain resume together")
	var original_digest := FileAccess.get_sha256(agent.save_path)
	agent.engine.generation = 11
	agent._save()
	var backups := Opponent._archive_paths(agent.save_path)
	check(backups.size() == 1 and agent.persistent, "second save creates archival backup")
	if backups.size() == 1:
		check(FileAccess.get_sha256(backups[0]) == original_digest, "backup preserves previous checkpoint bytes")
	var second_digest := FileAccess.get_sha256(agent.save_path)
	var second_snapshot := agent.engine.snapshot()
	agent.engine.generation = 12
	agent._save()
	backups = Opponent._archive_paths(agent.save_path)
	check(backups.size() == 1 and agent.persistent, "third save retains only one latest backup")
	if backups.size() == 1:
		check(FileAccess.get_sha256(backups[0]) == second_digest, "retained backup matches immediately preceding checkpoint")
	check(FileAccess.get_file_as_bytes(previous_path) == bytes, "backup pruning leaves prior revision brain untouched")
	var pending_path := agent.save_path + ".tmp"
	var pending := FileAccess.open(pending_path, FileAccess.WRITE)
	if pending != null:
		pending.store_string("unreviewed fixture")
		pending.close()
		var current_digest := FileAccess.get_sha256(agent.save_path)
		agent._save()
		check(not agent.persistent and FileAccess.get_file_as_string(pending_path) == "unreviewed fixture" and FileAccess.get_sha256(agent.save_path) == current_digest and Opponent._archive_paths(agent.save_path).size() == 1, "unreviewed pending checkpoint prevents overwrite and preserves backup")
		DirAccess.remove_absolute(pending_path)
	else:
		check(false, "pending fixture creation")
	DirAccess.remove_absolute(agent.save_path)
	if backups.size() == 1:
		var recovered := Opponent.new(true, 8, false)
		recovered.save_path = agent.save_path
		recovered.persistent = true
		recovered._load()
		check(not recovered.persistent and recovered.engine.snapshot() == second_snapshot, "missing active checkpoint recovers latest backup read-only")
	for backup in backups:
		DirAccess.remove_absolute(backup)
	DirAccess.remove_absolute(previous_path)
	DirAccess.remove_absolute(directory)


## Synthetic observations exercise causality without converted fight data.
func _check_balance_events() -> void:
	var agent := Opponent.new(true, 93, false)
	var fight := FightState.new(FightTables.new(), RuleSet.original())
	fight.round_state = RoundState.FIGHT
	fight.fighter_distance = 1000
	var me: FighterState = fight.fighters[agent.side]
	var enemy: FighterState = fight.fighters[1 - agent.side]
	for fighter in fight.fighters:
		fighter.health_max = 1000
		fighter.health = 1000
	agent.begin_match()
	agent.pad(fight)
	me.attack = 1
	me.cur_slot = 20
	enemy.health = 900
	enemy.in_reaction = 1
	fight.fight_clock += 1
	agent.observe(fight)
	check(agent._combo_hits == 0, "first hit cannot be a follow-up")
	var once := agent.score
	agent.observe(fight)
	check(is_equal_approx(agent.score, once), "duplicate observe cannot repeat damage reward")
	enemy.in_reaction = 0
	agent.pad(fight)
	me.cur_slot = 21
	enemy.health = 800
	enemy.in_reaction = 1
	fight.fight_clock += 1
	agent.observe(fight)
	check(agent._combo_hits == 0, "reaction caused by current hit is not a combo")
	agent.pad(fight)
	me.cur_slot = 22
	enemy.health = 700
	fight.fight_clock += 1
	agent.observe(fight)
	check(agent._combo_hits == 1, "new attack hits a previously reacting defender")
	agent.pad(fight)
	enemy.health = 650
	fight.fight_clock += 1
	agent.observe(fight)
	check(agent._combo_hits == 1, "multiple hits from same attack do not farm combo bonuses")
	fight.fighter_distance = 2300
	agent.pad(fight)
	me.cur_slot = 23
	enemy.health = 600
	fight.fight_clock += 1
	agent.observe(fight)
	check(agent._far_attempts == 0, "successful long-range attack is not a whiff")
	agent.pad(fight)
	me.cur_slot = 24
	me.whiffed = 1
	fight.fight_clock += 1
	agent.observe(fight)
	check(agent._far_attempts == 1, "far-started whiff counted once")
	agent.pad(fight)
	fight.fight_clock += 1
	agent.observe(fight)
	check(agent._far_attempts == 1, "held whiff flag is not counted repeatedly")
	# Punish must begin and land during an existing vulnerable recovery.
	me.whiffed = 0
	enemy.in_reaction = 0
	enemy.recover_frames = 10
	enemy.attack = 0
	enemy.attack_pending = 0
	agent.pad(fight)
	me.cur_slot = 25
	enemy.health = 500
	fight.fight_clock += 1
	agent.observe(fight)
	check(agent._punish_events == 1, "clean hit initiated in recovery earns punish credit")
	agent.pad(fight)
	enemy.health = 450
	fight.fight_clock += 1
	agent.observe(fight)
	check(agent._punish_events == 1, "same attack cannot farm punish events")

	check(Opponent.release_held_buttons(PadState.SQUARE | PadState.TRIANGLE | PadState.RIGHT, PadState.SQUARE) == (PadState.TRIANGLE | PadState.RIGHT), "release preserves fresh face button and direction")
	var prior_phase := agent._decision_left
	fight.freeze = 1
	check(agent.pad(fight) == 0 and agent._decision_left == prior_phase and agent._last_word == 0, "freeze emits neutral without advancing macro")
	var passive := Opponent.new(true, 94, false)
	passive.begin_match()
	passive.frames = 100
	passive._health_sum = 100.0
	passive._approach_credit = 4.0
	passive.score = 4.0
	check(is_zero_approx(passive.match_fitness(fight)), "zero damage approach farming removed at match boundary")
	var report := passive.match_report(fight)
	var objectives: PackedFloat32Array = report["objectives"]
	check(objectives[1] <= 0.350001 and objectives[2] <= 0.350001, "passive objectives bounded without damage")
	passive._late_passive_frames = 10000
	check(is_equal_approx(passive.match_fitness(fight), -8.0), "late trailing inactivity penalty is bounded")
	passive._survival_credit = 3.0
	passive.score += 3.0
	check(is_equal_approx(passive.match_fitness(fight), -8.0), "zero damage survival farming removed")
	passive._retreat_credit_frames = 10000
	check(is_equal_approx(passive.match_fitness(fight), -13.0), "retreat shaping is bounded")
	check(Opponent.moving_away(Vector2i.ZERO, Vector2i(-20, 0), Vector2i(100, 0)), "actual retreat detected")
	check(not Opponent.moving_away(Vector2i.ZERO, Vector2i(20, 0), Vector2i(100, 0)), "approach not labelled retreat")
	check(not Opponent.moving_away(Vector2i.ZERO, Vector2i(0, 20), Vector2i(100, 0)), "perpendicular movement not labelled retreat")
	var ranges: Dictionary = {}
	var key := Vector2i(3, 20)
	Opponent.remember_reach(ranges, key, 1200)
	check(Opponent.reach_limit(ranges, key) == 2000, "single hit does not establish reach")
	Opponent.remember_reach(ranges, key, 1300)
	check(Opponent.reach_limit(ranges, key) == 1700 and Opponent.reach_limit(ranges, Vector2i(4, 20)) == 2000, "reach is motion-bank and slot specific")
	check(Trial.matchup_correction({1: [100, 0.0]}, 0, 1) > 0.0 and Trial.matchup_correction({1: [100, 1.0]}, 0, 1) < 0.0, "frozen matchup correction rewards harder opponents")
	check(Trial.peer_correction(1000.0) == 0.0 and Trial.peer_correction(3000.0) == 15.0, "peer rating correction bounded")
	var trainer := Population.new(8)
	trainer.generation = 3
	check(trainer.peer_for(0).is_empty() and trainer.peer_for(1).is_empty(), "periodic two-CPU benchmark prevents peer-only specialization")


## All destructive fixture writes are confined to a unique synthetic directory.
func _check_corrupt_checkpoints() -> void:
	var directory := OS.get_user_data_dir().path_join("neat_corruption_test_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	if DirAccess.make_dir_recursive_absolute(directory) != OK:
		check(false, "corruption fixture directory")
		return
	var agent := Opponent.new(true, 191, false)
	agent.save_path = directory.path_join(Opponent.ACTIVE_SAVE_NAME)
	agent.persistent = true
	agent._save()
	var original := FileAccess.get_file_as_bytes(agent.save_path)
	if original.size() <= Opponent.CHECKPOINT_HEADER_BYTES:
		check(false, "valid compressed fixture created")
		return
	check(Opponent._checkpoint_valid(agent.save_path), "valid checksummed fixture accepted")
	var fixture := directory.path_join("corrupt.dat")
	var damaged := original.duplicate()
	damaged[damaged.size() - 1] = damaged[damaged.size() - 1] ^ 1
	var cases: Array[PackedByteArray] = [original.slice(0, 4), original.slice(0, 20), original.slice(0, original.size() - 1), damaged]
	var oversized := original.duplicate()
	oversized.encode_u32(4, Opponent.MAX_SAVE_BYTES + 1)
	cases.append(oversized)
	for bytes in cases:
		var file := FileAccess.open(fixture, FileAccess.WRITE)
		if file == null:
			check(false, "corruption fixture opened")
			continue
		file.store_buffer(bytes)
		file.close()
		check(not Opponent._checkpoint_valid(fixture), "truncated, oversized or checksum-damaged fixture rejected")
		check(FileAccess.get_file_as_bytes(agent.save_path) == original, "corruption test never changes valid checkpoint")
	# A corrupt active copy with a valid archived checkpoint must recover read-only.
	var backup := agent.save_path + ".backup-1-1-1"
	check(DirAccess.copy_absolute(agent.save_path, backup) == OK, "corruption recovery backup created")
	var active := FileAccess.open(agent.save_path, FileAccess.WRITE)
	if active != null:
		active.store_buffer(damaged)
		active.close()
		var recovered := Opponent.new(true, 193, false)
		recovered.save_path = agent.save_path
		recovered.persistent = true
		recovered._load()
		check(not recovered.persistent and recovered.engine.snapshot() == agent.engine.snapshot(), "corrupt active recovers archived brain without enabling writes")
		check(FileAccess.get_file_as_bytes(agent.save_path) == damaged and FileAccess.get_file_as_bytes(backup) == original, "recovery preserves corrupt and valid bytes")
	else:
		check(false, "corrupt active fixture opened")
	for name in DirAccess.get_files_at(directory):
		DirAccess.remove_absolute(directory.path_join(name))
	DirAccess.remove_absolute(directory)


func _check_pending_recovery() -> void:
	var directory := OS.get_user_data_dir().path_join("neat_pending_test_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	if DirAccess.make_dir_recursive_absolute(directory) != OK:
		check(false, "pending fixture directory")
		return
	var agent := Opponent.new(true, 277, false)
	agent.save_path = directory.path_join(Opponent.ACTIVE_SAVE_NAME)
	agent.persistent = true
	agent.engine.generation = 5
	agent._save()
	var active_path := agent.save_path
	var active_bytes := FileAccess.get_file_as_bytes(active_path)
	var staging_path := directory.path_join("staging.dat")
	agent.save_path = staging_path
	agent.engine.generation = 6
	agent._save()
	var pending_path := active_path + ".tmp"
	check(DirAccess.rename_absolute(staging_path, pending_path) == OK, "valid newer pending fixture")
	var pending_bytes := FileAccess.get_file_as_bytes(pending_path)
	var recovered := Opponent.new(true, 278, false)
	recovered.save_path = active_path
	recovered.persistent = true
	recovered._load()
	check(not recovered.persistent and recovered.engine.generation == 6, "newer valid pending progress selected read-only")
	check(FileAccess.get_file_as_bytes(active_path) == active_bytes and FileAccess.get_file_as_bytes(pending_path) == pending_bytes, "pending recovery preserves both checkpoint files")
	check(not Opponent.progress_at_least(Vector4i(5, 3, 2, 99), Vector4i(6, 0, 0, 0)), "older generation cannot supersede newer one")
	check(Opponent.progress_at_least(Vector4i(6, 1, 0, 0), Vector4i(6, 0, 2, 99)), "cursor takes precedence over pending trial count")
	check(not Opponent._metadata_valid({"skill": NAN}), "nonfinite checkpoint metadata rejected")
	check(Opponent._metadata_valid({}), "legacy optional metadata remains compatible")
	for name in DirAccess.get_files_at(directory):
		DirAccess.remove_absolute(directory.path_join(name))
	DirAccess.remove_absolute(directory)


func _check_polish() -> void:
	var move := Vector2i(4, 20)
	check(Opponent.next_attack_repeat(move, move, 2) == 3, "repeat uses observed move identity")
	check(Opponent.next_attack_repeat(move, Vector2i(5, 20), 20) == 1, "different motion bank resets streak")
	check(Opponent.next_attack_repeat(move, move, 255) == 255, "move streak bounded")
	check(is_equal_approx(Population.progress_difficulty(0.5, 0.8, 0.0, 0.1, 0.03), 0.5), "loss cannot raise difficulty despite smoothed prior wins")
	check(is_equal_approx(Population.progress_difficulty(0.5, 0.2, 1.0, 0.1, 0.03), 0.5), "win cannot lower difficulty despite smoothed prior losses")
	check(is_equal_approx(Population.progress_difficulty(0.5, 0.8, 0.5, 0.1, 0.03), 0.5), "draw leaves difficulty unchanged")
	var bank: Array[Dictionary] = []
	Trial.remember_combo(bank, {"actions": PackedInt32Array([5, 6]), "damage": 0.8})
	Trial.remember_combo(bank, {"actions": PackedInt32Array([5, 6]), "damage": 0.2})
	var combo: Dictionary = bank[0]
	check(bank.size() == 1 and Value.integer(combo["samples"]) == 2 and is_equal_approx(Value.number(combo["damage"]), 0.8) and is_equal_approx(Value.number(combo["mean_damage"]), 0.5), "combo keeps peak and average observation")
	check(Trial.combo_valid(combo) and not Trial.combo_valid({"actions": PackedInt32Array([5, 6]), "damage": 0.2, "mean_damage": 0.8}), "combo statistics validated")
	var pop := Population.new(118)
	var parent := pop.current()
	var original := parent.duplicate(true)
	var child := pop._gentle_offspring(parent)
	var original_edges: Dictionary = original["edges"]
	var child_edges: Dictionary = child["edges"]
	var differences := 0
	for key: int in original_edges:
		var old_edge: Array = original_edges[key]
		var new_edge: Array = child_edges[key]
		if not is_equal_approx(Value.number(old_edge[2]), Value.number(new_edge[2])):
			differences += 1
		check(absf(Value.number(old_edge[2]) - Value.number(new_edge[2])) <= 0.200001 and is_same(old_edge[3], new_edge[3]), "gentle descendant preserves topology and bounds weight change")
	check(parent == original and child_edges.size() == original_edges.size() and differences <= 4, "gentle descendant leaves parent unchanged")
	var all_nodes := pop._nodes(original_edges)
	var expected: Array[int] = []
	for node: int in all_nodes:
		if not Population._input_node(node):
			expected.append(node)
	check(pop._nodes(original_edges, false, true) == expected, "inference-only node ordering matches filtered original")


func _check_locomotion() -> void:
	var pop := Population.new(314)
	check(Population.has_movement_edges(pop.current()), "fresh genomes seed append-only locomotion links")
	var pruned_genome := {"edges": {
		0: [8, Population.EXTRA_OUTPUT_BASE, 1.0, true],
		1: [8, Population.EXTRA_OUTPUT_BASE + 2, 1.0, true]}}
	pop._prune(pruned_genome)
	check((pruned_genome["edges"] as Dictionary).size() == 2, "pruning preserves locomotion output links")
	var walk_fwd := Opponent.locomotion_command(PackedFloat32Array([0.8, 0.7, 0.0, 0.0, 0.0]), 4)
	check(walk_fwd.x == 1 and walk_fwd.y >= 10, "locomotion decodes sustained forward walk")
	var crouch_guard := Opponent.locomotion_command(PackedFloat32Array([0.8, -0.7, 0.8, 0.0, 0.0]), 4)
	check(crouch_guard.x == (2 | PadState.DOWN) and crouch_guard.y >= 12, "locomotion decodes diagonal crouch guard")
	var full_duck := Opponent.locomotion_command(PackedFloat32Array([0.8, 0.0, 0.8, 0.0, 0.0]), 4)
	check(full_duck.x == PadState.DOWN and full_duck.y >= 12, "locomotion holds bare DOWN long enough for full crouch")
	var full_jump := Opponent.locomotion_command(PackedFloat32Array([0.8, 0.0, 0.0, 0.8, 0.0]), 4)
	check(full_jump.x == PadState.UP and full_jump.y >= 11, "locomotion holds bare UP long enough to jump")
	var fwd_jump := Opponent.locomotion_command(PackedFloat32Array([0.8, 0.7, 0.0, 0.8, 0.0]), 4)
	check(fwd_jump.x == (1 | PadState.UP) and fwd_jump.y >= 11, "locomotion decodes forward jump")
	var sidestep := Opponent.locomotion_command(PackedFloat32Array([0.8, 0.0, 0.0, 0.8, 0.9]), 4)
	check(sidestep.x == PadState.UP and sidestep.y <= 5, "locomotion tap selector preserves quick sidestep")
	var hop := Opponent.locomotion_command(PackedFloat32Array([0.8, 0.7, 0.0, 0.8, 0.9]), 4)
	check(hop.x == (1 | PadState.UP) and hop.y >= 6 and hop.y <= 8, "locomotion tap selector decodes short forward hop")
	check(Opponent.movement_phase_frames(3, 4) >= 12 and Opponent.movement_phase_frames(4, 4) >= 11 and Opponent.movement_phase_frames(25, 2) == 2, "base duck and jump actions sustain Tekken hold thresholds without altering dashes")

	var agent := Opponent.new(true, 315, false)
	var fight := FightState.new(FightTables.new(), RuleSet.original())
	fight.round_state = RoundState.FIGHT
	fight.fighter_distance = 1000
	fight.fighters[1].screen_x = 100
	fight.fighters[0].screen_x = 200
	for fighter in fight.fighters:
		fighter.health_max = 1000
		fighter.health = 1000
	# Neural duck (diagonal crouch guard: DOWN | LEFT when facing right).
	agent.engine.current()["edges"] = {
		0: [8, Population.EXTRA_OUTPUT_BASE, 4.0, true],
		1: [8, Population.EXTRA_OUTPUT_BASE + 1, -4.0, true],
		2: [8, Population.EXTRA_OUTPUT_BASE + 2, 4.0, true]}
	agent.begin_match()
	for i in 12:
		check(agent.pad(fight) == (PadState.DOWN | PadState.LEFT), "neural controller holds crouch guard")
	# Neural forward jump (UP | RIGHT when facing right).
	agent.engine.current()["edges"] = {
		0: [8, Population.EXTRA_OUTPUT_BASE, 4.0, true],
		1: [8, Population.EXTRA_OUTPUT_BASE + 1, 4.0, true],
		2: [8, Population.EXTRA_OUTPUT_BASE + 3, 4.0, true]}
	agent.begin_match()
	for i in 11:
		check(agent.pad(fight) == (PadState.UP | PadState.RIGHT), "neural controller holds forward jump")
	# Ducking under a nearby whiffed attack earns evasion credit without horizontal displacement.
	agent.engine.current()["edges"] = {
		0: [8, Population.EXTRA_OUTPUT_BASE, 4.0, true],
		1: [8, Population.EXTRA_OUTPUT_BASE + 2, 4.0, true]}
	agent.begin_match()
	fight.fighters[0].attack = 1
	fight.fighters[0].whiffed = 0
	agent.pad(fight)
	fight.fighters[1].state = StateBit.CROUCHING
	fight.fighters[0].whiffed = 1
	fight.fight_clock += 1
	agent.observe(fight)
	check(agent._defense_events == 1, "ducking under a nearby whiffed attack earns evasion credit")


func _check_per_fighter_brains() -> void:
	var directory := OS.get_user_data_dir().path_join("neat_per_fighter_test_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	if DirAccess.make_dir_recursive_absolute(directory) != OK:
		check(false, "per-fighter fixture directory")
		return
	var legacy_shared := directory.path_join(Opponent.ACTIVE_SAVE_NAME)
	var shared_agent := Opponent.new(true, 401, false)
	shared_agent.save_path = legacy_shared
	shared_agent.persistent = true
	shared_agent.engine.generation = 9
	shared_agent._save()
	var shared_bytes := FileAccess.get_file_as_bytes(legacy_shared)

	var agent := Opponent.new(true, 402, false)
	agent.persistent = true
	agent.arcade_training = true
	agent.set_save_root(directory)
	check(agent.select_fighter_brain(Character.PAUL), "select Paul fighter brain")
	var paul_path := Opponent.fighter_save_path(Character.PAUL, directory)
	check(agent.save_path == paul_path and agent.engine.generation == 0 and Population.has_movement_edges(agent.engine.current()), "new fighter brain starts fresh at generation 0 with locomotion links")
	agent.engine.generation = 3
	agent.engine.champion = agent.engine.current().duplicate(true)
	agent.engine.champion_score = 42.0
	agent._save()
	agent.engine.generation = 4
	agent._save()
	agent.engine.generation = 5
	agent._save()
	var paul_snapshot := agent.engine.snapshot()
	check(Opponent._archive_paths(paul_path).size() == 1, "per-fighter brain retains only one latest backup")

	check(agent.select_fighter_brain(Character.JIN), "select Jin fighter brain")
	var jin_path := Opponent.fighter_save_path(Character.JIN, directory)
	check(agent.save_path == jin_path and jin_path != paul_path and agent.engine.generation == 0, "second fighter gets its own independent brain")
	agent.engine.generation = 7
	agent._save()
	var jin_snapshot := agent.engine.snapshot()
	agent.fighter_selector.observe(Character.JIN, Character.PAUL, 0.5, 1.0)
	agent._save_selector()

	check(agent.select_fighter_brain(Character.PAUL) and agent.engine.generation == 5, "switching back restores cached Paul brain")

	var reloaded := Opponent.new(true, 403, false)
	reloaded.persistent = true
	reloaded.arcade_training = true
	reloaded.set_save_root(directory)
	reloaded._load_selector()
	check(reloaded.fighter_selector.completed == 1, "shared fighter selector reloads separately from fighter brains")
	check(reloaded.select_fighter_brain(Character.PAUL) and reloaded.engine.snapshot() == paul_snapshot, "Paul brain reloads from its own file")
	check(reloaded.select_fighter_brain(Character.JIN) and reloaded.engine.snapshot() == jin_snapshot, "Jin brain reloads from its own file")
	check(not reloaded.peer_champion_for(Character.PAUL).is_empty(), "peer champion lookup loads another fighter's champion read-only")
	check(FileAccess.get_file_as_bytes(legacy_shared) == shared_bytes, "legacy shared brain bytes remain untouched")

	var brains_dir := Opponent.brains_directory(directory)
	if DirAccess.dir_exists_absolute(brains_dir):
		for name: String in DirAccess.get_files_at(brains_dir):
			DirAccess.remove_absolute(brains_dir.path_join(name))
		DirAccess.remove_absolute(brains_dir)
	for name: String in DirAccess.get_files_at(directory):
		DirAccess.remove_absolute(directory.path_join(name))
	DirAccess.remove_absolute(directory)
