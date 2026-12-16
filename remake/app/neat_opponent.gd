extends RefCounted
## Opt-in physical-pad neural controller. Training can use CPU or frozen NEAT peers.
## Each controller owns its recurrent memory, history and match observations.

const Population = preload("res://core/ai/neat_population.gd")
const Value = preload("res://core/ai/neat_value.gd")
const Trial = preload("res://core/ai/neat_trial.gd")
const FighterContext = preload("res://core/ai/neat_fighter_context.gd")
const OpponentModel = preload("res://core/ai/neat_opponent_model.gd")
const FighterSelector = preload("res://core/ai/neat_fighter_selector.gd")
const SAVE_NAME := "neat_population_v2.dat"
# Keep every pre-upgrade brain file read-only; new learning uses a new active file.
const OLDER_SAVE_NAME := "neat_population_v7.dat"
const V8_SAVE_NAME := "neat_population_v8.dat"
const V9_SAVE_NAME := "neat_population_v9.dat"
const PREVIOUS_SAVE_NAME := "neat_population_v10.dat"
const ACTIVE_SAVE_NAME := "neat_population_v11.dat"
const BRAINS_DIR_NAME := "brains"
const SELECTOR_SAVE_NAME := "neat_selector_v1.dat"
const MAX_BACKUPS := 1
const FIGHTER_SLUGS: Array[String] = [
	"paul", "law", "lei", "king", "yoshimitsu", "nina", "hwoarang", "xiaoyu",
	"eddy", "jin", "julia", "kuma", "bryan", "heihachi", "ogre", "mokujin",
	"gun_jack", "gon", "anna", "doctor_b", "true_ogre", "force_enemy"]
# Distinct from a legacy store_var length (bounded below 64 MiB).
const CHECKPOINT_MAGIC_V10 := 0x5441454E
const CHECKPOINT_MAGIC := 0x3141454E
const CHECKPOINT_HEADER_BYTES := 40
const MAX_SAVE_BYTES := 64 * 1024 * 1024
const LEGACY_SAVE_NAME := "neat_population.dat"
var save_path := ""
const VERSION := 2
# Relative 1=forward, 2=back. These are physical pad words, not injected moves.
# Multiple entries are executed in order; a final output evolves each phase's duration.
const ACTIONS := [
	[0], [1], [2], [PadState.DOWN], [PadState.UP], [PadState.SQUARE],
	[PadState.TRIANGLE], [PadState.CROSS], [PadState.CIRCLE], [1 | PadState.SQUARE],
	[2 | PadState.TRIANGLE], [PadState.DOWN | PadState.CROSS], [PadState.SQUARE | PadState.CROSS],
	[1 | PadState.TRIANGLE], [1 | PadState.CROSS], [1 | PadState.CIRCLE],
	[2 | PadState.SQUARE], [2 | PadState.CROSS], [2 | PadState.CIRCLE],
	[PadState.DOWN | PadState.SQUARE], [PadState.DOWN | PadState.TRIANGLE],
	[PadState.DOWN | PadState.CIRCLE], [PadState.SQUARE | PadState.TRIANGLE],
	[PadState.CROSS | PadState.CIRCLE], [PadState.TRIANGLE | PadState.CIRCLE],
	[1, 0, 1], [2, 0, 2], [PadState.DOWN, 0, 1 | PadState.DOWN, 1],
	[PadState.UP | PadState.SQUARE], [1 | PadState.SQUARE | PadState.TRIANGLE]]


var engine: Population
var policy_override: Dictionary = {}
var training := false
var side := 1
var arcade_training := false
var arcade_difficulty := 0.15
var arcade_skill := 0.5
var arcade_matches := 0
var fighter_selector := FighterSelector.new()
var selection_enemy := -1
var selection_difficulty := 0.0
var persistent := true
var difficulty := 0.5
var skill := 0.5
var frames := 0
var score := 0.0
var _histogram := PackedFloat32Array()
var _trial_combos: Array[Dictionary] = []
var _damage_dealt := 0.0
var _damage_taken := 0.0
var _defense_credit := 0.0
var _approach_credit := 0.0
var _passive_frames := 0
var _health_sum := 0.0
var _defense_events := 0
var _last_hit_action := -1
var _last_hit_damage := 0.0
var _hit_chain := PackedInt32Array()
var _chain_damage := 0.0
var _decisions := 0
var _attack_decisions := 0
var _action_switches := 0
var _spacing_frames := 0
var _distance_sum := 0.0
var _counter_events := 0
var _punish_events := 0
var _whiff_events := 0
var _combo_hits := 0
var _last_frame_distance := -1
var _frame_delta := 0.0
var _slow_attack_rate := 0.0
var _slow_guard_rate := 0.0
var _enemy_last_slot := -1
var _enemy_last_attack_slot := -1
var _enemy_repeat_rate := 0.0
var _enemy_switch_rate := 0.0
var _enemy_approach_rate := 0.0
var _enemy_retreat_rate := 0.0
var _enemy_crouch_rate := 0.0
var _enemy_whiff_rate := 0.0
var _enemy_recovery_rate := 0.0
var _enemy_attack_interval := 120
var _trial_group := 1
var _trial_level := 0
var _decision_left := 0
var _memory: Dictionary = {}
var _opponent_model := OpponentModel.new()
var _learning_reward := 0.0
var _round_balance := 0
var _phase := 0
var _phase_length := 4
var _prior_distance := -1
var _seen_round := -1
var _repeat := 0
var _old_enemy_attack := false
var _old_enemy_recovery := false
var _old_enemy_whiff := false
var _old_enemy_air := false
var _old_self_whiff := false
var _old_self_attack := false
var _old_self_slot := -1
var _old_enemy_reaction := false
var _attack_serial := 0
var _hit_attack_serial := -1
var _attack_action := -1
var _attack_repeat := 0
var _previous_attack_key := Vector2i(-1, -1)
var _counter_serial := -1
var _last_defensive_opening := -1000
var _defensive_counter_credit := 0.0
var loaded_checkpoint_path := ""
var _far_attempts := 0
var _attack_started_far := false
var _attack_start_distance := 0
var _attack_key := Vector2i(-1, -1)
var _observed_reach: Dictionary = {}
var _old_enemy_recover_frames := 0
var _attack_started_during_recovery := false
var _punished_serial := -1
var _late_passive_frames := 0
var _finished_match := false
var _old_self_frame := 0
var _old_enemy_frame := 0
var _old_self_position := Vector2i.ZERO
var _old_enemy_position := Vector2i.ZERO
var _retreat_credit_frames := 0
var _survival_credit := 0.0
var profile_enabled := false
var profile_decisions := 0
var profile_inference_usec := 0
var profile_save_usec := 0
var _enemy_attack_rate := 0.0
var _enemy_guard_rate := 0.0
var _enemy_attack_age := 120
var _enemy_was_attacking := false
var _last_taken_frame := -1000
var _last_block_frame := -1000
var _previous_delta := 0.0
var _last_dealt := 0.0
var _last_taken := 0.0
var _last_dodge := -1000
var _action := 0
var _override_raw := -1
var _last_hit := -1000
var _last_guard := false
var _active := false
var _old_health := 0.0
var _old_enemy := 0.0
var _old_dist := 0
var _old_round := 0
var _old_clock := 0
var _word := 0
var _last_word := 0
var _rng := RandomNumberGenerator.new()
var _base_seed := 1
var _save_root := ""
var active_fighter := -1
var _fighter_engines: Dictionary = {}
var _fighter_paths: Dictionary = {}
var _fighter_persistent: Dictionary = {}
var _fighter_meta: Dictionary = {}
var _selector_path := ""
var _selector_persistent := false

func _init(train: bool, seed_value: int, save_enabled: bool, seed_population: bool = true) -> void:
	training = train
	persistent = save_enabled
	_base_seed = seed_value
	engine = Population.new(seed_value, seed_population or save_enabled)
	_rng.seed = seed_value ^ 0x51A7
	if persistent:
		var directory := save_directory()
		if directory.is_empty() or not migrate_saves(directory, OS.get_user_data_dir()):
			Log.error("NEAT: Documents/Tekken3 could not be prepared; persistence disabled")
			persistent = false
		else:
			_save_root = directory
			save_path = directory.path_join(ACTIVE_SAVE_NAME)
			_load()
			_selector_path = brains_directory(directory).path_join(SELECTOR_SAVE_NAME)
			_selector_persistent = persistent
			_load_selector()
			Log.info("NEAT checkpoint: " + save_path)

static func fighter_slug(char_id: int) -> String:
	return FIGHTER_SLUGS[char_id] if char_id >= 0 and char_id < FIGHTER_SLUGS.size() else "char_%02d" % maxi(0, char_id)

static func fighter_save_name(char_id: int) -> String:
	var id := clampi(char_id, 0, 63)
	return "neat_brain_%02d_%s_v11.dat" % [id, fighter_slug(id)]

static func brains_directory(base_dir: String = "") -> String:
	var root := base_dir if not base_dir.is_empty() else save_directory()
	return root.path_join(BRAINS_DIR_NAME) if not root.is_empty() else ""

static func fighter_save_path(char_id: int, base_dir: String = "") -> String:
	var directory := brains_directory(base_dir)
	return directory.path_join(fighter_save_name(char_id)) if not directory.is_empty() else ""

func set_save_root(directory: String) -> void:
	_save_root = directory
	_selector_path = brains_directory(directory).path_join(SELECTOR_SAVE_NAME) if not directory.is_empty() else ""
	_selector_persistent = persistent and not _selector_path.is_empty()

## Switch the active combat brain to `char_id`'s dedicated per-fighter checkpoint.
## New fighters start fresh at generation 0; any legacy shared brain stays untouched.
func select_fighter_brain(char_id: int) -> bool:
	var id := clampi(char_id, 0, 63)
	if active_fighter >= 0:
		_fighter_engines[active_fighter] = engine
		_fighter_paths[active_fighter] = save_path
		_fighter_persistent[active_fighter] = persistent
		_fighter_meta[active_fighter] = {"difficulty": difficulty, "skill": skill, "play_rng": _rng.state}
	if active_fighter == id and _fighter_engines.has(id):
		return true
	if _fighter_engines.has(id):
		active_fighter = id
		engine = _fighter_engines[id] as Population
		save_path = str(_fighter_paths.get(id, ""))
		persistent = Value.flag(_fighter_persistent.get(id, false))
		var meta: Dictionary = _fighter_meta.get(id, {})
		difficulty = clampf(Value.number(meta.get("difficulty", 0.5)), 0.0, 1.0)
		skill = clampf(Value.number(meta.get("skill", 0.5)), 0.0, 1.0)
		_rng.state = Value.integer(meta.get("play_rng", _rng.state))
		loaded_checkpoint_path = save_path if not save_path.is_empty() and FileAccess.file_exists(save_path) else ""
		return true
	var fighter_seed := (_base_seed ^ (id * 0x9E3779B1 + 0x243F6A88)) & 0x7FFFFFFF
	var fighter_engine := Population.new(fighter_seed, true)
	active_fighter = id
	engine = fighter_engine
	difficulty = 0.5
	skill = 0.5
	_rng.seed = (fighter_seed ^ 0x51A7) & 0x7FFFFFFF
	loaded_checkpoint_path = ""
	if not _save_root.is_empty():
		var dir := brains_directory(_save_root)
		if dir.is_empty() or DirAccess.make_dir_recursive_absolute(dir) != OK:
			Log.error("NEAT: could not prepare fighter brains directory; persistence disabled")
			save_path = ""
			persistent = false
		else:
			save_path = fighter_save_path(id, _save_root)
			persistent = _selector_persistent
			_load_fighter_checkpoint(save_path)
			if loaded_checkpoint_path.is_empty() and persistent:
				Log.info("NEAT: fresh fighter brain ready for %s (%s)" % [fighter_slug(id), save_path])
	else:
		save_path = ""
		persistent = false
	_fighter_engines[id] = engine
	_fighter_paths[id] = save_path
	_fighter_persistent[id] = persistent
	_fighter_meta[id] = {"difficulty": difficulty, "skill": skill, "play_rng": _rng.state}
	return true

## Read-only lookup of another fighter's trained champion brain for cross-fighter sparring.
func peer_champion_for(char_id: int) -> Dictionary:
	var id := clampi(char_id, 0, 63)
	if _fighter_engines.has(id):
		var cached: Population = _fighter_engines[id] as Population
		return cached.champion.duplicate(true) if not cached.champion.is_empty() else {}
	if _save_root.is_empty():
		return {}
	var path := fighter_save_path(id, _save_root)
	if not FileAccess.file_exists(path):
		return {}
	var raw: Variant = _decode_checkpoint(path)
	if not raw is Dictionary:
		return {}
	var data: Dictionary = raw as Dictionary
	if Value.integer(data.get("version", -1), -1) != VERSION or not data.get("engine") is Dictionary:
		return {}
	var probe := Population.new(1, false)
	if not probe.restore(data["engine"] as Dictionary) or probe.champion.is_empty():
		return {}
	return probe.champion.duplicate(true)

## Setup supplies the exact Windows known-folder path (including OneDrive).
## Manual launches use Godot's OS Documents lookup.
static func save_directory() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--neat-save-dir="):
			var directory := arg.trim_prefix("--neat-save-dir=").simplify_path()
			return directory if directory.is_absolute_path() else ""
	var documents := OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	return documents.path_join("Tekken3") if not documents.is_empty() else ""

## Migrate both historical checkpoint generations without replacing a newer
## Documents save. Leave originals as archival copies, and mark migration once
## so deliberately resetting a Documents checkpoint never resurrects an old one.
static func migrate_saves(directory: String, old_directory: String) -> bool:
	if DirAccess.make_dir_recursive_absolute(directory) != OK:
		return false
	if has_migration_staging(directory):
		Log.warning("NEAT: interrupted brain migration requires manual review; all files retained")
		return false
	var marker := directory.path_join(".neat_migrated")
	if FileAccess.file_exists(marker):
		return true
	for name: String in [SAVE_NAME, LEGACY_SAVE_NAME]:
		var target := directory.path_join(name)
		if FileAccess.file_exists(target) or FileAccess.file_exists(target + ".bak") or FileAccess.file_exists(target + ".tmp"):
			continue
		# Copy the primary and its backup without overwriting existing Documents data.
		for suffix: String in ["", ".bak"]:
			var source := old_directory.path_join(name + suffix)
			if FileAccess.file_exists(source):
				var pending := target + suffix + ".migration.tmp"
				if FileAccess.file_exists(pending) or FileAccess.file_exists(target + suffix):
					Log.warning("NEAT: pre-existing migration file retained: " + pending)
					return false
				if DirAccess.copy_absolute(source, pending) != OK:
					return false
				var digest := FileAccess.get_sha256(source)
				if digest.is_empty() or FileAccess.get_sha256(pending) != digest or FileAccess.file_exists(target + suffix):
					return false
				if DirAccess.rename_absolute(pending, target + suffix) != OK:
					return false
				Log.info("NEAT: copied legacy checkpoint to " + target + suffix)
	var file := FileAccess.open(marker, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string("Documents checkpoint migration complete")
	file.flush()
	var ok := file.get_error() == OK
	file.close()
	return ok

static func has_migration_staging(directory: String) -> bool:
	if not DirAccess.dir_exists_absolute(directory):
		return false
	for name: String in DirAccess.get_files_at(directory):
		if name.begins_with("neat_population") and name.ends_with(".migration.tmp"):
			return true
	return false

func begin_match() -> void:
	_opponent_model.reset()
	frames = 0
	score = 0.0
	_histogram = PackedFloat32Array()
	_histogram.resize(ACTIONS.size())
	_trial_combos.clear()
	_damage_dealt = 0.0
	_damage_taken = 0.0
	_defense_credit = 0.0
	_defensive_counter_credit = 0.0
	_approach_credit = 0.0
	_passive_frames = 0
	_far_attempts = 0
	_late_passive_frames = 0
	_finished_match = false
	_retreat_credit_frames = 0
	_survival_credit = 0.0
	profile_decisions = 0
	profile_inference_usec = 0
	profile_save_usec = 0
	_observed_reach.clear()
	_health_sum = 0.0
	_defense_events = 0
	_decisions = 0
	_attack_decisions = 0
	_action_switches = 0
	_spacing_frames = 0
	_distance_sum = 0.0
	_counter_events = 0
	_punish_events = 0
	_whiff_events = 0
	_combo_hits = 0
	_trial_group = 1
	_trial_level = 0
	_decision_left = 0
	_action = 0
	_override_raw = -1
	_last_hit = -1000
	_last_guard = false
	_active = false
	_last_word = 0
	_reset_policy()
	_seen_round = -1
	_round_balance = 0
	_last_dodge = -1000

func _reset_policy() -> void:
	_memory.clear()
	_learning_reward = 0.0
	_decision_left = 0
	_phase = 0
	_action = 0
	_override_raw = -1
	_last_word = 0
	_prior_distance = -1
	_repeat = 0
	_last_dealt = 0.0
	_last_taken = 0.0
	_last_hit = -1000
	_last_guard = false
	_enemy_attack_rate = 0.0
	_enemy_guard_rate = 0.0
	_enemy_attack_age = 120
	_enemy_was_attacking = false
	_last_taken_frame = -1000
	_last_block_frame = -1000
	_previous_delta = 0.0
	_last_hit_action = -1
	_last_hit_damage = 0.0
	_hit_chain.clear()
	_chain_damage = 0.0
	_attack_serial = 0
	_hit_attack_serial = -1
	_attack_action = -1
	_attack_repeat = 0
	_previous_attack_key = Vector2i(-1, -1)
	_counter_serial = -1
	_last_defensive_opening = -1000
	_attack_started_far = false
	_attack_start_distance = 0
	_attack_key = Vector2i(-1, -1)
	_attack_started_during_recovery = false
	_punished_serial = -1
	_old_enemy_recover_frames = 0
	_old_self_attack = false
	_old_self_slot = -1
	_old_self_frame = 0
	_old_enemy_frame = 0
	_old_self_position = Vector2i.ZERO
	_old_enemy_position = Vector2i.ZERO
	_old_enemy_reaction = false
	_last_frame_distance = -1
	_frame_delta = 0.0
	_slow_attack_rate = 0.0
	_slow_guard_rate = 0.0
	_enemy_last_slot = -1
	_enemy_last_attack_slot = -1
	_enemy_repeat_rate = 0.0
	_enemy_switch_rate = 0.0
	_enemy_approach_rate = 0.0
	_enemy_retreat_rate = 0.0
	_enemy_crouch_rate = 0.0
	_enemy_whiff_rate = 0.0
	_enemy_recovery_rate = 0.0
	_enemy_attack_interval = 120
	_last_dodge = -1000

static func _health(f: FighterState) -> float:
	return clampf(float(f.health) / float(maxi(1, f.health_max)), 0.0, 1.0)

static func _combat(f: FightState) -> bool:
	return f.round_state == RoundState.FIGHT and f.pause_shown == 0 and f.paused_player == 0 and f.replay_playing == 0 and f.freeze == 0 and f.no_damage == 0

## Keep the curriculum query inside the controller so callers never need to
## resolve members through two preloaded script types.
func initial_arcade_difficulty() -> float:
	if arcade_matches == 0 and not engine.champion.is_empty():
		return clampf(0.15 + maxf(0.0, engine.champion_score) / 1000.0, 0.15, 0.45)
	return arcade_difficulty

func _policy() -> Dictionary:
	return policy_override if not policy_override.is_empty() else (engine.current() if training else engine.best())

func pad(f: FightState) -> int:
	_active = _combat(f)
	if not _active:
		# Pauses and hit freezes must not consume a macro or recurrent decision.
		# The simulator still samples the neutral pad at begin_frame.
		_last_word = 0
		_word = 0
		return 0
	if _seen_round != f.rounds_played:
		var own: FighterState = f.fighters[side]
		var rival: FighterState = f.fighters[1 - side]
		var balance: int = int(own.round_wins) - int(rival.round_wins)
		var mix := Value.number(_policy().get("reward_mix", 0.0))
		var carried: Dictionary = {}
		var long_memory: Dictionary = (_memory.get("long_memory", {}) as Dictionary).duplicate(true)
		if _seen_round >= 0 and mix > 0.0:
			Population.reinforce(_memory, clampf(_learning_reward + float(balance - _round_balance), -1.0, 1.0), mix)
			var traces: Dictionary = _memory.get("plastic_traces", {})
			for key: Variant in traces:
				carried[key] = 0.5 * Value.number(traces[key])
		_reset_policy()
		_opponent_model.break_sequence()
		if not long_memory.is_empty():
			_memory["long_memory"] = long_memory
		if not carried.is_empty():
			_memory["plastic_traces"] = carried
		_round_balance = balance
		_seen_round = f.rounds_played
	var self_f: FighterState = f.fighters[side]
	var enemy: FighterState = f.fighters[1 - side]
	if frames == 0:
		_trial_group = clampi(f.ai_difficulty, 0, 2)
		_trial_level = clampi(f.ai_level, 0, 9)
	_old_health = _health(self_f)
	_old_enemy = _health(enemy)
	_old_dist = f.fighter_distance
	_frame_delta = 0.0 if _last_frame_distance < 0 else clampf(float(_old_dist - _last_frame_distance) / 80.0, -1.0, 1.0)
	_last_frame_distance = _old_dist
	_old_round = f.rounds_played
	_old_clock = f.fight_clock
	_old_enemy_attack = enemy.attack != 0 or enemy.attack_pending != 0
	_old_enemy_recovery = enemy.recover_frames > 0
	_old_enemy_recover_frames = enemy.recover_frames
	_old_enemy_whiff = enemy.whiffed != 0
	_old_enemy_air = enemy.in_air != 0
	_old_self_whiff = self_f.whiffed != 0
	_old_self_attack = self_f.attack != 0 or self_f.attack_pending != 0
	_old_self_slot = self_f.cur_slot
	_old_self_frame = self_f.move_frame
	_old_self_position = Vector2i(self_f.pos_x, self_f.pos_z)
	_old_enemy_position = Vector2i(enemy.pos_x, enemy.pos_z)
	_old_enemy_reaction = enemy.in_reaction != 0
	# Causal rolling observations update every active frame, including during macros.
	_enemy_attack_rate = lerpf(_enemy_attack_rate, 1.0 if _old_enemy_attack else 0.0, 0.06)
	_enemy_guard_rate = lerpf(_enemy_guard_rate, 1.0 if enemy.guard != 0 else 0.0, 0.06)
	_slow_attack_rate = lerpf(_slow_attack_rate, 1.0 if _old_enemy_attack else 0.0, 0.012)
	_slow_guard_rate = lerpf(_slow_guard_rate, 1.0 if enemy.guard != 0 else 0.0, 0.012)
	_enemy_switch_rate = lerpf(_enemy_switch_rate, 1.0 if _enemy_last_slot >= 0 and enemy.cur_slot != _enemy_last_slot else 0.0, 0.05)
	_enemy_last_slot = enemy.cur_slot
	var enemy_onset := _old_enemy_attack and (not _enemy_was_attacking or enemy.cur_slot != _enemy_last_attack_slot or enemy.move_frame < _old_enemy_frame)
	if enemy_onset:
		_enemy_repeat_rate = lerpf(_enemy_repeat_rate, 1.0 if enemy.cur_slot == _enemy_last_attack_slot else 0.0, 0.25)
		_enemy_last_attack_slot = enemy.cur_slot
		_enemy_attack_interval = _enemy_attack_age
	var enemy_motion := float(enemy.vel_x * self_f.dir_x + enemy.vel_z * self_f.dir_z) / (maxf(1.0, float(_old_dist)) * 200.0)
	_enemy_approach_rate = lerpf(_enemy_approach_rate, clampf(-enemy_motion, 0.0, 1.0), 0.04)
	_enemy_retreat_rate = lerpf(_enemy_retreat_rate, clampf(enemy_motion, 0.0, 1.0), 0.04)
	_enemy_crouch_rate = lerpf(_enemy_crouch_rate, 1.0 if enemy.crouch_move != 0 else 0.0, 0.04)
	_enemy_whiff_rate = lerpf(_enemy_whiff_rate, 1.0 if _old_enemy_whiff else 0.0, 0.04)
	_enemy_recovery_rate = lerpf(_enemy_recovery_rate, 1.0 if _old_enemy_recovery else 0.0, 0.04)
	_enemy_attack_age = 0 if enemy_onset else mini(120, _enemy_attack_age + 1)
	_old_enemy_frame = enemy.move_frame
	_enemy_was_attacking = _old_enemy_attack
	_opponent_model.observe(_old_enemy_attack, _old_enemy_recovery, enemy.guard != 0, enemy.cur_slot, float(_old_dist) / 3500.0, _frame_delta, _enemy_attack_age, enemy_onset)
	if _decision_left <= 0:
		var phases := ACTIONS[_action] as Array
		if _override_raw < 0 and _phase + 1 < phases.size():
			_phase += 1
		else:
			var delta := 0.0 if _prior_distance < 0 else clampf(float(_old_dist - _prior_distance) / 350.0, -1.0, 1.0)
			var scale := maxf(1.0, float(_old_dist))
			var features := PackedFloat32Array([_old_health, _old_enemy,
				clampf(float(_old_dist) / 3500.0, 0.0, 1.0),
				1.0 if enemy.attack != 0 else 0.0,
				1.0 if self_f.in_reaction != 0 else 0.0,
				1.0 if enemy.in_reaction != 0 else 0.0,
				1.0 if self_f.in_air != 0 else 0.0,
				1.0 if enemy.in_air != 0 else 0.0, 1.0,
				1.0 if self_f.attack != 0 else 0.0,
				1.0 if enemy.attack_pending != 0 else 0.0,
				1.0 if self_f.attack_pending != 0 else 0.0,
				clampf(float(enemy.recover_frames) / 30.0, 0.0, 1.0),
				clampf(float(self_f.recover_frames) / 30.0, 0.0, 1.0),
				clampf(float(enemy.move_frame) / 60.0, 0.0, 1.0),
				clampf(float(self_f.move_frame) / 60.0, 0.0, 1.0),
				clampf(float(enemy.active_segs) / 4.0, 0.0, 1.0),
				clampf(float(self_f.active_segs) / 4.0, 0.0, 1.0),
				1.0 if enemy.guard != 0 else 0.0,
				1.0 if self_f.guard != 0 else 0.0, delta,
				clampf(float(enemy.vel_x * self_f.dir_x + enemy.vel_z * self_f.dir_z) / (scale * 200.0), -1.0, 1.0),
				clampf(float(self_f.vel_x * self_f.dir_x + self_f.vel_z * self_f.dir_z) / (scale * 200.0), -1.0, 1.0),
				clampf(float(self_f.rel_angle) / 32768.0, 0.0, 1.0),
				clampf(float(enemy.rel_angle) / 32768.0, 0.0, 1.0),
				clampf(float(f.timer) / 3600.0, 0.0, 1.0),
				clampf(float(f.round_frame) / 2400.0, 0.0, 1.0),
				1.0 if enemy.whiffed != 0 else 0.0,
				float(_action) / float(ACTIONS.size() - 1),
				clampf(_last_dealt * 5.0, 0.0, 1.0),
				clampf(_last_taken * 5.0, 0.0, 1.0),
				1.0 if enemy.crouch_move != 0 else 0.0,
				_enemy_attack_rate, _enemy_guard_rate, float(_enemy_attack_age) / 120.0,
				clampf(float(frames - _last_hit) / 120.0, 0.0, 1.0),
				clampf(float(frames - _last_taken_frame) / 120.0, 0.0, 1.0),
				clampf(delta - _previous_delta, -1.0, 1.0),
				1.0 if self_f.whiffed != 0 else 0.0,
				1.0 if enemy.attack_alert != 0 else 0.0,
				clampf(float(self_f.char_id) / 31.0, 0.0, 1.0),
				clampf(float(enemy.char_id) / 31.0, 0.0, 1.0)])
			var history := PackedFloat32Array([
				_frame_delta, _slow_attack_rate, _slow_guard_rate,
				clampf(float(frames - _last_block_frame) / 120.0, 0.0, 1.0),
				clampf(float(_repeat) / 8.0, 0.0, 1.0),
				clampf(float(_hit_chain.size()) / float(Trial.MAX_COMBO_LENGTH), 0.0, 1.0),
				clampf(float(self_f.vel_y) / 256.0, -1.0, 1.0),
				clampf(float(enemy.vel_y) / 256.0, -1.0, 1.0),
				clampf(float(self_f.vel_x * self_f.dir_z - self_f.vel_z * self_f.dir_x) / (scale * 200.0), -1.0, 1.0),
				clampf(float(enemy.vel_x * self_f.dir_z - enemy.vel_z * self_f.dir_x) / (scale * 200.0), -1.0, 1.0),
				1.0 if enemy.recover_frames > 0 and enemy.attack == 0 else 0.0,
				1.0 if self_f.recover_frames > 0 and self_f.attack == 0 else 0.0,
				_enemy_repeat_rate, _enemy_switch_rate, _enemy_approach_rate, _enemy_retreat_rate,
				_enemy_crouch_rate, _enemy_whiff_rate, _enemy_recovery_rate, float(_enemy_attack_interval) / 120.0])
			features = FighterContext.append_to(features, self_f, enemy, history)
			features.append_array(_opponent_model.features())
			_previous_delta = delta
			var genome := _policy()
			var inference_start := Time.get_ticks_usec() if profile_enabled else 0
			var outputs: PackedFloat32Array = engine.evaluate(genome, features, _memory, _learning_reward)
			if profile_enabled:
				profile_decisions += 1
				profile_inference_usec += Time.get_ticks_usec() - inference_start
			_learning_reward = 0.0
			var previous := _action
			_action = 0
			for i in range(1, ACTIONS.size()):
				if outputs[i] > outputs[_action]:
					_action = i
			var base_phase := Population.phase_frames(genome, outputs[ACTIONS.size()])
			_override_raw = -1
			var move_cmd := locomotion_command(Population.movement_outputs(_memory), base_phase) if Population.has_movement_edges(genome) else Vector2i(-1, 0)
			if move_cmd.x >= 0:
				_override_raw = move_cmd.x
				_action = locomotion_action_index(_override_raw)
			# Combo archives are observational only: the policy chooses every attack.
			if not training and _rng.randf() < lerpf(0.40, 0.02, difficulty):
				_override_raw = -1
				_action = _rng.randi_range(0, ACTIONS.size() - 1)
			if _histogram.size() == ACTIONS.size():
				_histogram[_action] += 1.0
			_decisions += 1
			if previous != _action:
				_action_switches += 1
			var first_raw := _override_raw if _override_raw >= 0 else Value.integer((ACTIONS[_action] as Array)[0])
			if (first_raw & PadState.FACE_BUTTONS) != 0:
				_attack_decisions += 1
			_repeat = _repeat + 1 if previous == _action else 0
			_phase = 0
			_phase_length = move_cmd.y if _override_raw >= 0 else movement_phase_frames(_action, base_phase)
			if not training:
				if _override_raw >= 0:
					_phase_length = move_cmd.y
				else:
					_phase_length = movement_phase_frames(_action, clampi(roundi(float(base_phase) * lerpf(2.0, 0.75, difficulty)), 2, 16))
			_prior_distance = _old_dist
			_last_dealt = 0.0
			_last_taken = 0.0
		_decision_left = _phase_length
	_decision_left -= 1
	var sequence := ACTIONS[_action] as Array
	var raw := _override_raw if _override_raw >= 0 else Value.integer(sequence[_phase])
	var forward := PadState.RIGHT if self_f.screen_x < enemy.screen_x else PadState.LEFT
	var back := PadState.LEFT if forward == PadState.RIGHT else PadState.RIGHT
	_word = raw & ~3
	if raw & 1:
		_word |= forward
	if raw & 2:
		_word |= back
	if _decision_left == 0 and (_last_word & _word & PadState.FACE_BUTTONS) != 0:
		# Release only previously held buttons; do not erase a new button edge.
		_word = release_held_buttons(_word, _last_word)
	_last_word = _word
	return _word

## Tekken 3 requires sustained holds to walk smoothly, enter full crouch
## (>= 11f on bare DOWN) or launch a full jump (>= 9f on bare UP); short
## bare UP/DOWN presses only trigger sidesteps.
static func movement_phase_frames(action_index: int, base_phase: int) -> int:
	match action_index:
		1, 2:
			return maxi(base_phase, 10)
		3:
			return maxi(base_phase, 12)
		4:
			return maxi(base_phase, 11)
		_:
			return base_phase

## Decode append-only locomotion outputs [gate, horizontal, duck, jump, tap]
## into Vector2i(relative_raw_pad, hold_frames), or Vector2i(-1, 0) when inactive.
static func locomotion_command(move_out: PackedFloat32Array, base_phase: int) -> Vector2i:
	if move_out.size() < Population.EXTRA_OUTPUTS or move_out[0] <= 0.0:
		return Vector2i(-1, 0)
	var raw := 0
	if move_out[1] > 0.25:
		raw |= 1
	elif move_out[1] < -0.25:
		raw |= 2
	var duck := move_out[2]
	var jump := move_out[3]
	if jump > 0.15 and jump > duck:
		raw |= PadState.UP
	elif duck > 0.15:
		raw |= PadState.DOWN
	if raw == 0:
		return Vector2i(-1, 0)
	var quick_tap := move_out[4] > 0.35
	var hold := maxi(base_phase, 10)
	if (raw & PadState.UP) != 0:
		if (raw & 3) == 0 and quick_tap:
			hold = clampi(base_phase, 3, 5)
		elif (raw & 3) != 0 and quick_tap:
			hold = clampi(base_phase, 6, 8)
		else:
			hold = maxi(base_phase, 11)
	elif (raw & PadState.DOWN) != 0:
		if (raw & 3) == 0 and quick_tap:
			hold = clampi(base_phase, 3, 5)
		else:
			hold = maxi(base_phase, 12)
	return Vector2i(raw, hold)

static func locomotion_action_index(raw: int) -> int:
	if (raw & PadState.UP) != 0:
		return 4
	if (raw & PadState.DOWN) != 0:
		return 3
	if (raw & 2) != 0:
		return 2
	return 1

## If a different button is pressed, retain its edge and release only overlapping
## held face bits. Directions and other physical buttons remain intact.
static func release_held_buttons(word: int, previous: int) -> int:
	return word & ~(previous & PadState.FACE_BUTTONS)

func observe(f: FightState) -> void:
	if not _active or f.rounds_played != _old_round or f.replay_playing != 0:
		return
	var me: FighterState = f.fighters[side]
	var enemy: FighterState = f.fighters[1 - side]
	var dealt := maxf(0.0, _old_enemy - _health(enemy))
	var taken := maxf(0.0, _old_health - _health(me))
	if f.fight_clock <= _old_clock and dealt == 0.0 and taken == 0.0:
		return
	# Consume this pre-step snapshot exactly once, even if a caller observes twice.
	_active = false
	frames += 1
	_distance_sum += clampf(float(_old_dist) / 3500.0, 0.0, 1.0)
	if _old_dist >= 450 and _old_dist <= 1500:
		_spacing_frames += 1
	_damage_dealt += dealt
	_damage_taken += taken
	_health_sum += _health(me)
	# Actual damage retains full credit; only bonus shaping is discounted for spam.
	score += dealt * 100.0 - taken * 75.0
	# Attribute a hit to the action that actually started the attack, not a later
	# decision issued during the move's startup or recovery.
	var attacking := me.attack != 0 or me.attack_pending != 0
	if attacking and (not _old_self_attack or me.cur_slot != _old_self_slot or me.move_frame < _old_self_frame):
		_attack_serial += 1
		_attack_action = _action
		_attack_start_distance = _old_dist
		_attack_key = Vector2i(me.bank_type, me.cur_slot)
		_attack_repeat = next_attack_repeat(_previous_attack_key, _attack_key, _attack_repeat)
		_previous_attack_key = _attack_key
		_attack_started_far = _old_dist > reach_limit(_observed_reach, _attack_key)
		# A punish needs an opening at startup, not merely a recovery flag
		# caused by our hit later. Require the enemy to be out of active attack.
		_attack_started_during_recovery = not _old_enemy_attack and not _old_enemy_reaction and not _old_enemy_air and (_old_enemy_recover_frames > 0 or _old_enemy_whiff)
	var variety := 1.0 / (1.0 + 0.15 * float(maxi(0, _attack_repeat - 2)))
	_last_dealt += dealt
	_last_taken += taken
	_learning_reward = clampf(_learning_reward + 5.0 * (dealt - taken), -1.0, 1.0)
	if taken > 0.0:
		_last_defensive_opening = -1000
		_last_taken_frame = frames
		_hit_chain.clear()
		_chain_damage = 0.0
		_hit_attack_serial = -1
	if not _old_self_whiff and me.whiffed != 0 and dealt == 0.0:
		score -= 0.30
		_whiff_events += 1
		# Count repeated actual whiffs, not held input frames or legitimate hits.
		score -= minf(0.35, 0.05 * float(maxi(0, _attack_repeat - 3)))
		if _attack_started_far:
			_far_attempts += 1
			_attack_started_far = false
		_learning_reward = clampf(_learning_reward - 0.05, -1.0, 1.0)
	# A recovered defender ends the previous combo before the next clean hit.
	if not _old_enemy_reaction and not _old_enemy_air and dealt == 0.0:
		_hit_chain.clear()
		_chain_damage = 0.0
	if dealt > 0.0:
		_attack_started_far = false
		# Counter-hit and juggle state are recorded on the defender by Combat.
		if enemy.counter_hit != 0 and enemy.guarded == 0 and taken == 0.0 and _counter_serial != _attack_serial:
			score += dealt * 25.0 * variety
			_counter_events += 1
			_counter_serial = _attack_serial
			if frames - _last_defensive_opening <= 24:
				var counter_credit := minf(dealt * 12.0 * variety, maxf(0.0, 6.0 - _defensive_counter_credit))
				_defensive_counter_credit += counter_credit
				score += counter_credit
				_last_defensive_opening = -1000
		if enemy.guarded == 0 and _attack_action >= 0 and _hit_attack_serial != _attack_serial:
			remember_reach(_observed_reach, _attack_key, _attack_start_distance)
		if enemy.guarded == 0 and _attack_started_during_recovery and _punished_serial != _attack_serial and not _old_enemy_attack and not _old_enemy_reaction and (_old_enemy_recover_frames > 0 or _old_enemy_whiff) and taken == 0.0:
			score += dealt * 18.0 * variety
			_punish_events += 1
			_punished_serial = _attack_serial
		# A follow-up needs a previously reacting/airborne defender, an actual
		# new attack and a clean hit; the current hit's reaction is not proof.
		if enemy.guarded == 0 and _attack_action >= 0 and taken == 0.0:
			var new_attack := _hit_attack_serial != _attack_serial
			var chained := new_attack and frames - _last_hit <= 45 and (_old_enemy_reaction or _old_enemy_air) and not _hit_chain.is_empty()
			if chained:
				score += dealt * 20.0 * variety
				_combo_hits += 1
				if _hit_chain.size() >= Trial.MAX_COMBO_LENGTH:
					_hit_chain = PackedInt32Array([_last_hit_action])
					_chain_damage = _last_hit_damage
				_hit_chain.append(_attack_action)
				_chain_damage = minf(2.0, _chain_damage + dealt)
				Trial.remember_combo(_trial_combos, {"actions": _hit_chain.duplicate(), "damage": _chain_damage})
			elif new_attack or _hit_chain.is_empty():
				_hit_chain = PackedInt32Array([_attack_action])
				_chain_damage = dealt
			else:
				_chain_damage = minf(2.0, _chain_damage + dealt)
			_hit_attack_serial = _attack_serial
			_last_hit_action = _attack_action
			_last_hit_damage = dealt
		else:
			_hit_chain.clear()
			_chain_damage = 0.0
			_hit_attack_serial = -1
		_last_hit = frames
	var guarding := me.guarded != 0
	if guarding and not _last_guard and _old_enemy_attack and _old_dist < 2000 and frames - _last_block_frame > 12:
		var credit := minf(0.60, maxf(0.0, 8.0 - _defense_credit))
		_defense_credit += credit
		score += credit
		_defense_events += 1
		_learning_reward = clampf(_learning_reward + 0.08 * credit / 0.60, -1.0, 1.0)
		_last_block_frame = frames
		_last_defensive_opening = frames
	_last_guard = guarding
	# A nearby attack that actually whiffs while we move, duck or jump without taking damage.
	var evaded := ((_word & PadState.DIRECTIONS) != 0 and absi(f.fighter_distance - _old_dist) >= 8) \
		or ((me.state & StateBit.CROUCHING) != 0 and (_word & PadState.DOWN) != 0) \
		or (me.in_air != 0 and me.in_reaction == 0)
	if _old_enemy_attack and not _old_enemy_whiff and enemy.whiffed != 0 and taken == 0.0 and _old_dist < 1800 and evaded and frames - _last_dodge > 30:
		var credit := minf(0.35, maxf(0.0, 8.0 - _defense_credit))
		_defense_credit += credit
		score += credit
		_defense_events += 1
		_learning_reward = clampf(_learning_reward + 0.05 * credit / 0.35, -1.0, 1.0)
		_last_dodge = frames
		_last_defensive_opening = frames
	if _old_dist > 1500 and f.fighter_distance < _old_dist:
		var credit := minf(minf(float(_old_dist - f.fighter_distance) / 4000.0, 0.03), maxf(0.0, 4.0 - _approach_credit))
		_approach_credit += credit
		score += credit
	# Penalize unproductive inactivity, not stun, recovery or legitimate defence.
	var free_to_act := me.in_reaction == 0 and me.recover_frames == 0 and me.attack == 0 and me.attack_pending == 0 and me.in_air == 0
	if free_to_act and not _old_enemy_attack and dealt == 0.0 and taken == 0.0 and (_word & PadState.FACE_BUTTONS) == 0 and f.fighter_distance >= _old_dist:
		_passive_frames += 1
		# Extra pressure only while trailing late in a timed round. A leading
		# fighter can still defend, and infinite-time practice is excluded.
		if f.timer_stopped == 0 and f.timer > 0 and f.timer <= 600 and _old_health + 0.02 < _old_enemy:
			_late_passive_frames += 1
	# Distance penalty is assessed only after a far-started attack actually whiffs.
	# Survival is intentionally tiny relative to damage and winning.
	if frames <= 3600:
		var credit := 0.001 * _health(me)
		_survival_credit += credit
		score += credit
	# Only actual retreat while free to act and not facing an attack counts.
	if free_to_act and not _old_enemy_attack and dealt == 0.0 and taken == 0.0 and _old_health <= _old_enemy and f.fighter_distance > _old_dist + 8 and moving_away(_old_self_position, Vector2i(me.pos_x, me.pos_z), _old_enemy_position):
		_retreat_credit_frames += 1

## Per-motion-bank and move-slot observed startup range. Unknown moves retain
## the previous conservative threshold. Two clean hits are needed before using
## the estimate, and a generous margin avoids penalising legitimate lunges.
static func next_attack_repeat(previous: Vector2i, current_move: Vector2i, count: int) -> int:
	return mini(255, count + 1) if previous == current_move else 1

static func moving_away(before: Vector2i, after: Vector2i, opponent_position: Vector2i) -> bool:
	var direction := Vector2(before) - Vector2(opponent_position)
	var displacement := Vector2(after) - Vector2(before)
	return direction.dot(displacement) > 0.0

static func reach_limit(samples: Dictionary, key: Vector2i) -> int:
	var entry: Vector2i = samples.get(key, Vector2i.ZERO)
	if entry.x < 2:
		return 2000
	return clampi(entry.y + 400, 900, 3500)

static func remember_reach(samples: Dictionary, key: Vector2i, distance: int) -> void:
	if key.x < 0 or key.y < 0 or distance < 0 or distance > 3500:
		return
	if not samples.has(key) and samples.size() >= 128:
		return
	var entry: Vector2i = samples.get(key, Vector2i.ZERO)
	samples[key] = Vector2i(mini(255, entry.x + 1), maxi(entry.y, distance))

func match_fitness(f: FightState) -> float:
	var result := f.match_result
	var fitness := score + 35.0 * float(f.fighters[side].round_wins - f.fighters[1 - side].round_wins)
	if result == side + 1:
		fitness += 100.0
	elif result == 2 - side:
		fitness -= 60.0
	# Bounded efficiency shaping, gated by actual damage to avoid farming movement.
	var effectiveness := clampf(_damage_dealt, 0.0, 1.0)
	var precision := clampf(float(_counter_events + _punish_events) / float(maxi(1, _attack_decisions)), 0.0, 1.0)
	var spacing := float(_spacing_frames) / float(maxi(1, frames))
	fitness += effectiveness * (8.0 * precision + 5.0 * spacing + minf(6.0, float(_combo_hits)))
	fitness -= minf(5.0, 0.08 * float(_whiff_events))
	fitness -= minf(6.0, 0.15 * float(_far_attempts))
	# No-hit movement/defense cannot dominate match outcomes or objective elites.
	fitness -= (1.0 - effectiveness) * (_approach_credit + _survival_credit)
	fitness -= minf(5.0, 0.02 * float(maxi(0, _retreat_credit_frames - 90)))
	# Prefer converting attack decisions into damage rather than repeated empty inputs.
	fitness += minf(8.0, 80.0 * _damage_dealt / float(maxi(1, _attack_decisions)))
	fitness -= minf(12.0, 0.02 * float(maxi(0, _passive_frames - 120)))
	fitness -= minf(8.0, 0.04 * float(maxi(0, _late_passive_frames - 60)))
	# Excess passive reward cannot outweigh losing the damage exchange.
	if _damage_dealt < _damage_taken:
		fitness -= minf(6.0, float(_defense_events) * 0.08)
	return fitness

func match_report(f: FightState) -> Dictionary:
	var descriptor := _histogram.duplicate()
	var total := 0.0
	for n in descriptor:
		total += n
	for i in descriptor.size():
		descriptor[i] /= maxf(1.0, total)
	var decisions := float(maxi(1, _decisions))
	var duration := float(maxi(1, frames))
	descriptor.append_array(PackedFloat32Array([
		clampf(float(_attack_decisions) / decisions, 0.0, 1.0),
		clampf(float(_action_switches) / decisions, 0.0, 1.0),
		clampf(_distance_sum / duration, 0.0, 1.0),
		clampf(float(_spacing_frames) / duration, 0.0, 1.0),
		clampf(float(_defense_events) * 60.0 / duration, 0.0, 1.0),
		clampf(float(_counter_events + _punish_events) / decisions, 0.0, 1.0),
		clampf(float(_combo_hits) / decisions, 0.0, 1.0),
		clampf(float(_whiff_events) / decisions, 0.0, 1.0)]))
	var rounds := maxf(1.0, float(f.fighters[side].round_wins + f.fighters[1 - side].round_wins))
	var objectives := PackedFloat32Array([
		clampf(_damage_dealt / rounds, 0.0, 1.0),
		clampf(0.7 * (1.0 - _damage_taken / rounds) + minf(0.3, _defense_credit / (rounds * 20.0)), 0.0, 1.0) * lerpf(0.35, 1.0, clampf(_damage_dealt / rounds, 0.0, 1.0)),
		clampf(_health_sum / float(maxi(1, frames)), 0.0, 1.0) * lerpf(0.35, 1.0, clampf(_damage_dealt / rounds, 0.0, 1.0))])
	return {"score": match_fitness(f), "character": clampi(f.fighters[side].char_id, 0, 63),
		"group": _trial_group, "level": _trial_level, "descriptor": descriptor,
		"opponent": clampi(f.fighters[1 - side].char_id, 0, 63),
		"objectives": objectives, "combos": _trial_combos.duplicate(true),
		"outcome": 1.0 if f.match_result == side + 1 else (0.5 if f.match_result == 3 else 0.0)}

func finish(f: FightState) -> bool:
	if _finished_match or frames == 0 or f.match_result == 0:
		return false
	_finished_match = true
	var result := f.match_result
	var fitness := match_fitness(f)
	if training:
		if not engine.record_trial(match_report(f)):
			Log.warning("NEAT: invalid match report; evaluation not advanced")
			return false
		if arcade_training:
			var won := 1.0 if result == side + 1 else (0.5 if result == 3 else 0.0)
			# Ogre's transformation is one match, attributed to its initial VS opponent.
			if selection_enemy >= 0:
				fighter_selector.observe(f.fighters[side].char_id, selection_enemy, selection_difficulty, won)
				selection_enemy = -1
			record_arcade_result(won)
	else:
		var player_result := 1.0 if result == 1 else (0.0 if result == 2 else 0.5)
		skill = lerpf(skill, player_result, 0.2)
		difficulty = Population.progress_difficulty(difficulty, skill, player_result, 0.15, 0.04)
	if persistent:
		_save()
		if arcade_training and _selector_persistent and not _selector_path.is_empty():
			_save_selector()
	var fighter_tag := (" [" + fighter_slug(active_fighter) + "]") if active_fighter >= 0 else ""
	Log.info("NEAT%s: fitness %.2f, generation %d, next genome %d/%d, difficulty %.2f" %
		[fighter_tag, fitness, engine.generation, engine.cursor + 1, engine.population.size(), difficulty])
	return true

## Select at the real VS boundary, after the ladder reveals the opponent.
func choose_arcade_fighter(candidates: PackedInt32Array, enemy: int, difficulty_value: float) -> int:
	selection_enemy = enemy
	selection_difficulty = difficulty_value
	return fighter_selector.choose(candidates, enemy, difficulty_value, _rng, engine.matchup_stats)

func record_arcade_result(won: float) -> void:
	arcade_skill = lerpf(arcade_skill, clampf(won, 0.0, 1.0), 0.18)
	arcade_difficulty = Population.progress_difficulty(arcade_difficulty, arcade_skill, won, 0.10, 0.03)
	arcade_matches += 1

func status() -> String:
	var save_status := " | SAVE: " + ("ready" if persistent else "read-only")
	var fighter_tag := (" [" + fighter_slug(active_fighter) + "]") if active_fighter >= 0 else ""
	if arcade_training:
		return "NEAT Arcade%s | gen %d | genome %d/%d | trial %d/%d | fitness %.1f | COM %d%% | matches %d | fighter learning %d" % [fighter_tag, engine.generation, engine.cursor + 1, engine.population.size(), engine.pending_trials.size(), Trial.MATCHES, score, arcade_difficulty * 100.0, arcade_matches, fighter_selector.completed] + save_status
	return "NEAT %s%s | gen %d | genome %d/%d | trial %d/%d | fitness %.1f | difficulty %.0f%% | species %d | mutation %.2fx | Elo %.0f | niches %d | edge budget %d" % [
		"training" if training else "play", fighter_tag, engine.generation, engine.cursor + 1, engine.population.size(), engine.pending_trials.size(), Trial.MATCHES, score, difficulty * 100.0, engine.species_count, engine.mutation_scale, Population.rating(engine.current()), engine.style_map.size(), engine.edge_budget] + save_status

## Only the coordinator calls this; evaluation workers never write checkpoints.
func record_training_report(report: Dictionary) -> bool:
	if not engine.record_trial(report):
		return false
	if persistent:
		var save_start := Time.get_ticks_usec() if profile_enabled else 0
		_save()
		if profile_enabled:
			profile_save_usec = Time.get_ticks_usec() - save_start
	return true

func _read_fighter(path: String) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var raw: Variant = _decode_checkpoint(path)
	if not raw is Dictionary:
		return false
	var data: Dictionary = raw as Dictionary
	if Value.integer(data.get("version", -1), -1) != VERSION or not data.get("engine") is Dictionary or not _metadata_valid(data):
		return false
	if not engine.restore(data["engine"] as Dictionary):
		return false
	difficulty = clampf(Value.number(data.get("difficulty", 0.5)), 0.0, 1.0)
	skill = clampf(Value.number(data.get("skill", 0.5)), 0.0, 1.0)
	_rng.state = Value.integer(data.get("play_rng", _rng.state))
	loaded_checkpoint_path = path
	return true

func _load_fighter_checkpoint(path: String) -> void:
	if _read_fighter(path):
		if FileAccess.file_exists(path + ".tmp"):
			persistent = false
			var active_progress := _progress_key()
			if _read_fighter(path + ".tmp") and not progress_at_least(_progress_key(), active_progress):
				if not _read_fighter(path):
					Log.error("NEAT: fighter primary became unavailable during pending review; saving remains disabled")
			Log.warning("NEAT: pending fighter checkpoint retained; saving disabled until manually reviewed: " + path)
		return
	for suffix: String in [".tmp", ".bak"]:
		if _read_fighter(path + suffix):
			persistent = false
			Log.warning("NEAT: recovered fighter checkpoint read-only; saving disabled: " + path + suffix)
			return
	var backups := _archive_paths(path)
	for backup in backups:
		if _read_fighter(backup):
			persistent = false
			Log.warning("NEAT: recovered timestamped fighter checkpoint read-only: " + backup)
			return
	if not backups.is_empty() or FileAccess.file_exists(path) or FileAccess.file_exists(path + ".bak") or FileAccess.file_exists(path + ".tmp"):
		persistent = false
		Log.error("NEAT: existing fighter checkpoint unreadable; saving disabled: " + path)

func _read_selector(path: String) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var raw: Variant = _decode_checkpoint(path)
	if not raw is Dictionary:
		return false
	var data: Dictionary = raw as Dictionary
	if Value.integer(data.get("version", -1), -1) != VERSION or not _metadata_valid(data):
		return false
	var selector := FighterSelector.new()
	if data.has("fighter_selector") and not selector.restore(data["fighter_selector"]):
		return false
	fighter_selector = selector
	arcade_difficulty = clampf(Value.number(data.get("arcade_difficulty", 0.15)), 0.0, 1.0)
	arcade_skill = clampf(Value.number(data.get("arcade_skill", 0.5)), 0.0, 1.0)
	arcade_matches = maxi(0, Value.integer(data.get("arcade_matches", 0)))
	return true

func _load_selector() -> void:
	if _selector_path.is_empty():
		return
	if _read_selector(_selector_path):
		if FileAccess.file_exists(_selector_path + ".tmp"):
			_selector_persistent = false
			persistent = false
			Log.warning("NEAT: pending selector checkpoint retained; saving disabled")
		return
	for suffix: String in [".tmp", ".bak"]:
		if _read_selector(_selector_path + suffix):
			_selector_persistent = false
			persistent = false
			Log.warning("NEAT: recovered selector checkpoint read-only; saving disabled")
			return
	var backups := _archive_paths(_selector_path)
	for backup in backups:
		if _read_selector(backup):
			_selector_persistent = false
			persistent = false
			Log.warning("NEAT: recovered timestamped selector checkpoint read-only: " + backup)
			return
	if not backups.is_empty() or FileAccess.file_exists(_selector_path) or FileAccess.file_exists(_selector_path + ".bak") or FileAccess.file_exists(_selector_path + ".tmp"):
		_selector_persistent = false
		persistent = false
		Log.error("NEAT: existing selector checkpoint unreadable; saving disabled")

func _save_selector() -> void:
	if not _selector_persistent or _selector_path.is_empty():
		return
	var dir := _selector_path.get_base_dir()
	if DirAccess.make_dir_recursive_absolute(dir) != OK:
		_selector_persistent = false
		persistent = false
		Log.error("NEAT: could not prepare selector directory; saving disabled")
		return
	var payload := {"version": VERSION, "arcade_difficulty": arcade_difficulty,
		"arcade_skill": arcade_skill, "arcade_matches": arcade_matches,
		"fighter_selector": fighter_selector.snapshot()}
	if not _write_checked_checkpoint(_selector_path, payload, _selector_valid):
		_selector_persistent = false
		persistent = false

static func _selector_valid(path: String) -> bool:
	var raw: Variant = _decode_checkpoint(path)
	if not raw is Dictionary:
		return false
	var data: Dictionary = raw as Dictionary
	if Value.integer(data.get("version", -1), -1) != VERSION or not _metadata_valid(data):
		return false
	var selector_probe := FighterSelector.new()
	return not data.has("fighter_selector") or selector_probe.restore(data["fighter_selector"])

func _read(path: String) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var raw: Variant = _decode_checkpoint(path)
	if not raw is Dictionary:
		return false
	var data: Dictionary = raw as Dictionary
	if Value.integer(data.get("version", -1), -1) != VERSION or not data.get("engine") is Dictionary or not _metadata_valid(data):
		return false
	var selector := FighterSelector.new()
	if data.has("fighter_selector") and not selector.restore(data["fighter_selector"]):
		return false
	if not engine.restore(data["engine"] as Dictionary):
		return false
	fighter_selector = selector
	difficulty = clampf(Value.number(data.get("difficulty", 0.5)), 0.0, 1.0)
	skill = clampf(Value.number(data.get("skill", 0.5)), 0.0, 1.0)
	arcade_difficulty = clampf(Value.number(data.get("arcade_difficulty", 0.15)), 0.0, 1.0)
	arcade_skill = clampf(Value.number(data.get("arcade_skill", 0.5)), 0.0, 1.0)
	arcade_matches = maxi(0, Value.integer(data.get("arcade_matches", 0)))
	_rng.state = Value.integer(data.get("play_rng", _rng.state))
	loaded_checkpoint_path = path
	return true

## Import legacy checkpoints read-only, including their backup or pending copy.
## A new active file is created only after a valid restore or on a clean install.
func _load() -> void:
	if has_migration_staging(save_path.get_base_dir()):
		persistent = false
		Log.error("NEAT: interrupted brain migration retained; saving disabled")
		return
	if _read(save_path):
		if FileAccess.file_exists(save_path + ".tmp"):
			persistent = false
			# Prefer a valid pending checkpoint only if it is not behind the
			# active population. Both originals remain untouched.
			_consider_pending(save_path)
			Log.warning("NEAT: pending checkpoint retained; saving disabled until manually reviewed")
		return
	for suffix: String in [".tmp", ".bak"]:
		if _read(save_path + suffix):
			persistent = false
			Log.warning("NEAT: recovered revision-11 checkpoint read-only; saving disabled to preserve existing files")
			return
	# A missing or corrupt active file must not silently fall back to an older revision.
	var backups := _archive_paths(save_path)
	for backup in backups:
		if _read(backup):
			persistent = false
			Log.warning("NEAT: recovered timestamped checkpoint read-only: " + backup)
			return
	if not backups.is_empty() or FileAccess.file_exists(save_path) or FileAccess.file_exists(save_path + ".bak") or FileAccess.file_exists(save_path + ".tmp"):
		persistent = false
		Log.error("NEAT: existing revision-11 checkpoint unreadable; saving disabled")
		return
	# Prefer the latest prior brain; never silently fall back to an older
	# generation if a newer version exists but cannot be decoded.
	for name: String in [PREVIOUS_SAVE_NAME, V9_SAVE_NAME, V8_SAVE_NAME, OLDER_SAVE_NAME]:
		var previous := save_path.get_base_dir().path_join(name)
		var previous_found := false
		for suffix: String in ["", ".bak", ".tmp"]:
			var source := previous + suffix
			if FileAccess.file_exists(source):
				previous_found = true
				if _read(source):
					if suffix != "" or FileAccess.file_exists(previous + ".tmp"):
						persistent = false
						if suffix == "":
							_consider_pending(previous)
						Log.warning("NEAT: prior checkpoint recovery requires review; saving disabled")
					Log.info("NEAT: prior brain imported read-only from " + source)
					return
		var previous_backups := _archive_paths(previous)
		for backup in previous_backups:
			if _read(backup):
				persistent = false
				Log.warning("NEAT: prior archived brain recovered read-only: " + backup)
				return
		if previous_found or not previous_backups.is_empty():
			persistent = false
			Log.error("NEAT: prior checkpoint unreadable; saving disabled")
			return
	var legacy := save_path.get_base_dir().path_join(SAVE_NAME)
	var found := false
	for suffix: String in ["", ".bak", ".tmp"]:
		var source := legacy + suffix
		if FileAccess.file_exists(source):
			found = true
			if _read(source):
				if suffix != "" or FileAccess.file_exists(legacy + ".tmp"):
					persistent = false
					if suffix == "":
						_consider_pending(legacy)
					Log.warning("NEAT: legacy recovery requires review; saving disabled")
				Log.info("NEAT: legacy brain imported read-only from " + source)
				return
	var v1 := save_path.get_base_dir().path_join(LEGACY_SAVE_NAME)
	if found or FileAccess.file_exists(v1) or FileAccess.file_exists(v1 + ".bak") or FileAccess.file_exists(v1 + ".tmp"):
		persistent = false
		Log.error("NEAT: no compatible legacy checkpoint; saving disabled rather than replacing learned progress")
		return
	if DirAccess.dir_exists_absolute(save_path.get_base_dir()):
		for name: String in DirAccess.get_files_at(save_path.get_base_dir()):
			if name.begins_with("neat_population") and name.contains(".dat"):
				persistent = false
				Log.error("NEAT: unrecognized checkpoint retained; saving disabled: " + name)
				return

## Caller has already loaded a valid primary and disabled persistence.
func _consider_pending(primary: String) -> void:
	var active_progress := _progress_key()
	if _read(primary + ".tmp") and not progress_at_least(_progress_key(), active_progress):
		if not _read(primary):
			Log.error("NEAT: primary became unavailable during pending review; saving remains disabled")

func _progress_key() -> Vector4i:
	return Vector4i(engine.generation, engine.cursor, engine.pending_trials.size(), mini(arcade_matches, 2147483647))

static func progress_at_least(candidate: Vector4i, baseline: Vector4i) -> bool:
	for i in 4:
		if candidate[i] != baseline[i]:
			return candidate[i] > baseline[i]
	return true

static func _metadata_valid(data: Dictionary) -> bool:
	for key: String in ["difficulty", "skill", "arcade_difficulty", "arcade_skill"]:
		if data.has(key):
			var value := Value.number(data[key], NAN)
			if not is_finite(value) or value < 0.0 or value > 1.0:
				return false
	if data.has("arcade_matches") and (not data["arcade_matches"] is int or Value.integer(data["arcade_matches"], -1) < 0):
		return false
	return not data.has("play_rng") or data["play_rng"] is int

func _save() -> void:
	if not persistent or save_path.is_empty():
		return
	var payload := {"version": VERSION, "engine": engine.snapshot(), "difficulty": difficulty,
		"skill": skill, "play_rng": _rng.state, "arcade_difficulty": arcade_difficulty,
		"arcade_skill": arcade_skill, "arcade_matches": arcade_matches,
		"fighter_selector": fighter_selector.snapshot()}
	if active_fighter >= 0:
		payload["fighter"] = active_fighter
	if _write_checked_checkpoint(save_path, payload, _checkpoint_valid):
		loaded_checkpoint_path = save_path
	else:
		persistent = false
	if active_fighter >= 0:
		_fighter_persistent[active_fighter] = persistent

static func _write_checked_checkpoint(target_save_path: String, payload: Dictionary, validator: Callable) -> bool:
	var temp := target_save_path + ".tmp"
	if FileAccess.file_exists(temp):
		Log.error("NEAT: existing pending checkpoint preserved; saving disabled")
		return false
	var raw: PackedByteArray = var_to_bytes(payload)
	if raw.is_empty() or raw.size() > MAX_SAVE_BYTES:
		Log.error("NEAT: checkpoint exceeds safe serialization size; existing files retained")
		return false
	var compressed: PackedByteArray = raw.compress(FileAccess.COMPRESSION_ZSTD)
	if compressed.is_empty() or compressed.size() > MAX_SAVE_BYTES:
		Log.error("NEAT: checkpoint compression failed; existing files retained")
		return false
	var checksum := checkpoint_digest(compressed)
	if checksum.size() != 32:
		Log.error("NEAT: checksum creation failed; existing files retained")
		return false
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		Log.warning("NEAT: could not open checkpoint; persistence disabled")
		return false
	file.store_32(CHECKPOINT_MAGIC)
	file.store_32(raw.size())
	file.store_buffer(checksum)
	file.store_buffer(compressed)
	file.flush()
	var err := file.get_error()
	file.close()
	if err != OK:
		Log.error("NEAT: checkpoint write failed; pending and existing files retained")
		return false
	var path := ProjectSettings.globalize_path(target_save_path)
	var backup_path := target_save_path + ".backup-%d-%d-%d" % [int(Time.get_unix_time_from_system()), OS.get_process_id(), Time.get_ticks_usec()]
	var backup := ProjectSettings.globalize_path(backup_path)
	var pending := ProjectSettings.globalize_path(temp)
	var created_backup := ""
	if not Value.flag(validator.call(temp)):
		Log.error("NEAT: pending checkpoint failed validation; all files retained")
		return false
	if FileAccess.file_exists(target_save_path):
		# Keep a known valid backup rather than replacing it with a corrupt primary.
		if Value.flag(validator.call(target_save_path)):
			var digest := FileAccess.get_sha256(path)
			if digest.is_empty() or FileAccess.file_exists(backup) or DirAccess.copy_absolute(path, backup) != OK or digest != FileAccess.get_sha256(backup):
				Log.warning("NEAT: checkpoint backup failed; keeping primary and pending files")
				return false
			created_backup = backup_path.get_file()
		else:
			Log.error("NEAT: invalid active checkpoint retained; saving disabled")
			return false
	if DirAccess.rename_absolute(pending, path) != OK:
		Log.warning("NEAT: checkpoint rename failed; backup and pending files retained")
		return false
	_prune_backups(target_save_path, created_backup, MAX_BACKUPS)
	return true


## Validate a serialized checkpoint without mutating the live engine or selector.
static func _checkpoint_valid(path: String) -> bool:
	var raw: Variant = _decode_checkpoint(path)
	if not raw is Dictionary:
		return false
	var data: Dictionary = raw as Dictionary
	if Value.integer(data.get("version", -1), -1) != VERSION or not data.get("engine") is Dictionary or not _metadata_valid(data):
		return false
	var probe := Population.new(1, false)
	var selector_probe := FighterSelector.new()
	return probe.restore(data["engine"] as Dictionary) and (not data.has("fighter_selector") or selector_probe.restore(data["fighter_selector"]))


## Both historical uncompressed and new compressed checkpoints use safe Variant
## decoding without objects, with a bound on stored and expanded bytes.
static func checkpoint_digest(data: PackedByteArray) -> PackedByteArray:
	var hashing := HashingContext.new()
	if hashing.start(HashingContext.HASH_SHA256) != OK or hashing.update(data) != OK:
		return PackedByteArray()
	return hashing.finish()

static func _decode_checkpoint(path: String) -> Variant:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return null
	var length := file.get_length()
	if length < 4 or length > MAX_SAVE_BYTES + CHECKPOINT_HEADER_BYTES:
		file.close()
		return null
	var marker := file.get_32()
	if marker != CHECKPOINT_MAGIC and marker != CHECKPOINT_MAGIC_V10:
		file.seek(0)
		var legacy: Variant = null
		if marker <= MAX_SAVE_BYTES and marker == length - 4:
			legacy = file.get_var(false)
		file.close()
		return legacy
	var header_size := CHECKPOINT_HEADER_BYTES if marker == CHECKPOINT_MAGIC else 8
	if length <= header_size or length - header_size > MAX_SAVE_BYTES:
		file.close()
		return null
	var expected := file.get_32()
	if expected <= 0 or expected > MAX_SAVE_BYTES:
		file.close()
		return null
	var digest := PackedByteArray()
	if marker == CHECKPOINT_MAGIC:
		digest = file.get_buffer(32)
	var compressed: PackedByteArray = file.get_buffer(length - header_size)
	file.close()
	if compressed.size() != length - header_size:
		return null
	if marker == CHECKPOINT_MAGIC and (digest.size() != 32 or checkpoint_digest(compressed) != digest):
		return null
	var decoded: PackedByteArray = compressed.decompress(expected, FileAccess.COMPRESSION_ZSTD)
	if decoded.size() != expected:
		return null
	return bytes_to_var(decoded)

static func _backup_timestamp(path: String, prefix: String) -> PackedInt64Array:
	var name := path.get_file()
	if name.begins_with(prefix):
		var parts := name.trim_prefix(prefix).split("-")
		if parts.size() == 3 and parts[0].is_valid_int() and parts[1].is_valid_int() and parts[2].is_valid_int():
			return PackedInt64Array([parts[0].to_int(), parts[2].to_int(), parts[1].to_int()])
	return PackedInt64Array()

static func _archive_paths(path: String) -> Array[String]:
	var backups: Array[String] = []
	var directory := path.get_base_dir()
	if not DirAccess.dir_exists_absolute(directory):
		return backups
	var prefix := path.get_file() + ".backup-"
	for name: String in DirAccess.get_files_at(directory):
		if name.begins_with(prefix):
			backups.append(directory.path_join(name))
	backups.sort_custom(func(a: String, b: String) -> bool:
		var left := FileAccess.get_modified_time(a)
		var right := FileAccess.get_modified_time(b)
		if left != right:
			return left > right
		var left_key := _backup_timestamp(a, prefix)
		var right_key := _backup_timestamp(b, prefix)
		if left_key.size() == 3 and right_key.size() == 3:
			for i in 3:
				if left_key[i] != right_key[i]:
					return left_key[i] > right_key[i]
		return a > b)
	return backups

static func _prune_backups(path: String, keep_name: String = "", limit: int = MAX_BACKUPS) -> void:
	if limit < 0 or not FileAccess.file_exists(path):
		return
	var backups := _archive_paths(path)
	if backups.size() <= limit:
		return
	var kept := 0
	var retained: Dictionary = {}
	if not keep_name.is_empty() and limit > 0:
		for backup: String in backups:
			if backup.get_file() == keep_name:
				retained[backup] = true
				kept += 1
				break
	for backup: String in backups:
		if retained.has(backup):
			continue
		if kept < limit:
			retained[backup] = true
			kept += 1
			continue
		var target := ProjectSettings.globalize_path(backup)
		if DirAccess.remove_absolute(target) != OK:
			Log.warning("NEAT: could not remove old checkpoint backup: " + backup)
