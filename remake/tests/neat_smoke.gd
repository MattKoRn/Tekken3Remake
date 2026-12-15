extends SceneTree
## Standalone smoke test: godot --headless --path remake --script res://tests/neat_smoke.gd
const Population = preload("res://core/ai/neat_population.gd")
const Value = preload("res://core/ai/neat_value.gd")
const Arcade = preload("res://app/neat_arcade.gd")
const Opponent = preload("res://app/neat_opponent.gd")
const RealtimeClock = preload("res://app/neat_realtime_clock.gd")
var failures := 0

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("NEAT FAIL: " + message)

func _initialize() -> void:
	var headless := load("res://app/neat_headless.gd") as GDScript
	check(headless != null and headless.can_instantiate(), "headless entry point compiles")
	var arcade_headless := load("res://app/neat_arcade_headless.gd") as GDScript
	check(arcade_headless != null and arcade_headless.can_instantiate(), "headless Arcade entry point compiles")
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
	check(resumed.cursor == 0 and resumed.best()["edges"] == old_genome["edges"], "old champion preserved and reevaluated")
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
	if failures == 0:
		print("NEAT smoke checks passed")
	quit(0 if failures == 0 else 1)

## Synthetic state: exercises the real controller without converted game assets.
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
