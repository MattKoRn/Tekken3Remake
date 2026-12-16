extends SceneTree
## Render-free VS training. Optional isolated subprocesses evaluate disjoint genomes;
## only the coordinator records results in cursor order and writes the checkpoint.
const Opponent = preload("res://app/neat_opponent.gd")
const Value = preload("res://core/ai/neat_value.gd")
const Trial = preload("res://core/ai/neat_trial.gd")
const Population = preload("res://core/ai/neat_population.gd")
const RealtimeClock = preload("res://app/neat_realtime_clock.gd")
const MAX_STEPS := 24000
var content: FightContent

func _initialize() -> void:
	_run.call_deferred()

func _option(args: PackedStringArray, key: String, fallback: String) -> String:
	for arg in args:
		if arg.begins_with(key + "="):
			return arg.substr(key.length() + 1)
	return fallback

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	# A --script SceneTree is parsed before project autoload identifiers exist.
	var assets := root.get_node_or_null(^"Assets") as AssetCatalog
	if assets == null or not assets.is_available() or assets.arcade_only():
		printerr("NEAT headless: converted PlayStation assets required")
		quit(1)
		return
	content = FightContent.load_from(AssetCatalog.ROOT)
	var job := _option(args, "--worker-job", "")
	if not job.is_empty():
		quit(_worker(job, _option(args, "--worker-index", "0").to_int()))
		return
	var seed_text := _option(args, "--seed", "")
	var seed_value := Time.get_ticks_usec() & 0x7FFFFFFF if seed_text.is_empty() else seed_text.to_int() & 0x7FFFFFFF
	var agent := Opponent.new(true, seed_value, not ("--neat-fresh" in args))
	var require_save := not ("--neat-fresh" in args)
	if require_save and not agent.persistent:
		printerr("NEAT competitive: checkpoint recovery requires review; no training started")
		quit(2)
		return
	agent.profile_enabled = "--neat-profile" in args
	var workers := clampi(_option(args, "--workers", "1").to_int(), 1, mini(8, maxi(1, OS.get_processor_count())))
	if agent.profile_enabled and workers > 1:
		print("NEAT profile: using one worker for per-match attribution")
		workers = 1
	var limit := maxi(0, _option(args, "--matches", "0").to_int())
	var char_text := _option(args, "--char", "")
	var pinned_char := clampi(char_text.to_int(), 0, Trial.ROSTER_SIZE - 1) if not char_text.is_empty() else -1
	var active_char := pinned_char if pinned_char >= 0 else posmod(seed_value, Trial.ROSTER_SIZE)
	var done := 0
	var started := Time.get_ticks_msec()
	var stop_path := _option(args, "--neat-stop-file", "")
	while limit == 0 or done < limit:
		if not stop_path.is_empty() and FileAccess.file_exists(stop_path):
			print("NEAT competitive: graceful stop requested at match boundary")
			break
		agent.select_fighter_brain(active_char)
		if require_save and not agent.persistent:
			printerr("NEAT competitive: fighter checkpoint recovery requires review; no training started")
			quit(2)
			return
		var count := (agent.engine.population.size() - agent.engine.cursor) * Trial.MATCHES - agent.engine.pending_trials.size()
		if limit > 0:
			count = mini(count, limit - done)
		# Keep one genome's trials on the same fighter brain before rotating.
		if pinned_char < 0:
			count = mini(count, Trial.MATCHES - agent.engine.pending_trials.size())
		# Bound batch duration and checkpoint loss to one wave of workers.
		count = mini(count, workers)
		var match_seed := (int(agent.engine.rng.seed) + agent.engine.generation) & 0x7FFFFFFF if seed_text.is_empty() else seed_value
		var scores: Array[Dictionary] = []
		if workers == 1 or count == 1:
			# Commit after every match, preserving deterministic resume.
			var report := _evaluate(agent, match_seed, agent.engine.pending_trials.size(), active_char)
			if not Trial.report_valid(report):
				printerr("NEAT headless: incomplete match; checkpoint unchanged")
				quit(1)
				return
			scores.append(report)
		else:
			scores = _parallel(agent, match_seed, count, mini(workers, count), active_char)
			if scores.size() != count:
				printerr("NEAT headless: worker failure; batch not recorded")
				quit(1)
				return
		for report in scores:
			if not agent.record_training_report(report):
				printerr("NEAT headless: invalid report")
				quit(1)
				return
			if require_save and not agent.persistent:
				printerr("NEAT competitive: persistence disabled; stopping to protect checkpoints")
				quit(2)
				return
			if agent.profile_enabled:
				print("NEAT profile | decisions %d | inference %.3f ms/decision | checkpoint %.3f ms" % [agent.profile_decisions, float(agent.profile_inference_usec) / (1000.0 * float(maxi(1, agent.profile_decisions))), float(agent.profile_save_usec) / 1000.0])
			var fitness := Value.number(report["score"])
			done += 1
			print("%s | opponent %s | COM curriculum %.0f%% | last %.2f | completed %d | %.2f matches/min" % [agent.status(), "NEAT" if Value.flag(report.get("peer", false)) else "CPU", agent.engine.curriculum * 100.0, fitness, done, float(done) * 60000.0 / maxf(1.0, float(Time.get_ticks_msec() - started))])
		if pinned_char < 0 and agent.engine.pending_trials.is_empty():
			active_char = (active_char + 1) % Trial.ROSTER_SIZE
		await process_frame
	quit(0)

static func _opponent_for(agent: Opponent, fighter_id: int, trial_index: int) -> int:
	var offset := 1 + posmod(agent.engine.generation * Trial.MATCHES + trial_index + fighter_id, Trial.ROSTER_SIZE - 1)
	var candidate := (fighter_id + offset) % Trial.ROSTER_SIZE
	if trial_index == 0 and agent.engine.generation % 4 == 3 and not agent.engine.matchup_reference.is_empty():
		var worst := 0.5
		for opp in Trial.ROSTER_SIZE:
			if opp == fighter_id:
				continue
			var key := fighter_id * Trial.ROSTER_SIZE + opp
			if agent.engine.matchup_reference.has(key):
				var entry: Array = agent.engine.matchup_reference[key]
				var samples := Value.integer(entry[0])
				if samples >= 3:
					var estimate := (Value.number(entry[1]) * float(samples) + 2.0) / float(samples + 4)
					if estimate < worst:
						worst = estimate
						candidate = opp
	return candidate

func _evaluate(agent: Opponent, seed_value: int, trial_index: int, fighter_id: int) -> Dictionary:
	var setup := FightSetup.new()
	var opp_id := _opponent_for(agent, fighter_id, trial_index)
	var peer_genome := agent.engine.peer_for(trial_index)
	if not peer_genome.is_empty():
		var rival_brain := agent.peer_champion_for(opp_id)
		if not rival_brain.is_empty():
			peer_genome = rival_brain
	agent.side = (agent.engine.generation * Trial.MATCHES + trial_index + floori(float(agent.engine.generation) / 140.0)) % 2
	var peer: Opponent = null
	if peer_genome.is_empty():
		setup.cpu[1 - agent.side] = 1
		var difficulty := agent.engine.curriculum_parameters(trial_index)
		setup.ai_difficulty = difficulty.x
		setup.ai_level = difficulty.y
	else:
		peer = Opponent.new(true, seed_value, false, false)
		peer.engine = agent.engine
		peer.side = 1 - agent.side
		peer.policy_override = peer_genome
		peer.begin_match()
	setup.seed = (seed_value + trial_index * 104729) & 0x7FFFFFFF
	setup.chars[agent.side] = fighter_id
	setup.chars[1 - agent.side] = opp_id
	setup.unlocked = (1 << Trial.ROSTER_SIZE) - 1
	var sim := FightSimulation.new(content, setup, RuleSet.original())
	agent.begin_match()
	var clock := RealtimeClock.new()
	var pads := PackedInt32Array([0, 0])
	for i in MAX_STEPS:
		clock.wait_for_step()
		pads[agent.side] = agent.pad(sim.fight)
		if peer != null:
			pads[peer.side] = peer.pad(sim.fight)
		sim.step(pads)
		agent.observe(sim.fight)
		if peer != null:
			peer.observe(sim.fight)
		if sim.finished and sim.fight.match_result != 0 and agent.frames > 0:
			var report := agent.match_report(sim.fight)
			report["peer"] = peer != null
			if peer != null:
				report["peer_elo"] = Population.rating(peer_genome)
				var peer_descriptor: PackedFloat32Array = peer_genome.get("descriptor", PackedFloat32Array()) as PackedFloat32Array
				var cell := Population.style_cell(peer_descriptor)
				if cell >= 0:
					report["peer_style"] = cell
			return report
		if sim.exit_requested:
			break
	return {}

func _write(path: String, value: Variant) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_var(value, false)
	file.flush()
	var ok := file.get_error() == OK
	file.close()
	return ok

func _read(path: String) -> Variant:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > 16 * 1024 * 1024:
		return null
	return file.get_var(false)

func _parallel(agent: Opponent, seed_value: int, count: int, workers: int, fighter_id: int) -> Array[Dictionary]:
	var directory := Opponent.save_directory()
	if directory.is_empty() or DirAccess.make_dir_recursive_absolute(directory) != OK:
		return []
	var job := directory.path_join("neat_job_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	if not _write(job, {"engine": agent.engine.snapshot(), "seed": seed_value, "count": count, "workers": workers, "fighter": fighter_id}):
		return []
	var pids: Array[int] = []
	var failed := false
	for i in workers:
		var pid := OS.create_process(OS.get_executable_path(), PackedStringArray([
			"--headless", "--log-file", job + ".log.%d" % i,
			"--path", ProjectSettings.globalize_path("res://"), "--script",
			"res://app/neat_headless.gd", "--", "--worker-job=" + job, "--worker-index=" + str(i)]))
		if pid < 0:
			failed = true
			break
		pids.append(pid)
	var deadline := Time.get_ticks_msec() + maxi(3600000, ceili(float(count) / float(workers)) * (MAX_STEPS * 17 + 60000))
	for pid in pids:
		while not failed and OS.is_process_running(pid):
			if Time.get_ticks_msec() >= deadline:
				failed = true
				break
			OS.delay_msec(50)
	if failed:
		for pid in pids:
			if OS.is_process_running(pid):
				OS.kill(pid)
	var merged: Dictionary = {}
	for i in workers:
		var result_path := job + ".%d" % i
		var result: Variant = _read(result_path)
		if not result is Dictionary:
			failed = true
		else:
			var records := result as Dictionary
			for index: Variant in records:
				if not index is int or merged.has(index) or not Trial.report_valid(records[index]):
					failed = true
				else:
					merged[index] = records[index]
		if FileAccess.file_exists(result_path):
			DirAccess.remove_absolute(result_path)
	DirAccess.remove_absolute(job)
	var scores: Array[Dictionary] = []
	if failed or merged.size() != count:
		printerr("NEAT worker logs: " + job + ".log.*")
		return scores
	for i in workers:
		var log_path := job + ".log.%d" % i
		if FileAccess.file_exists(log_path):
			DirAccess.remove_absolute(log_path)
	for i in count:
		var index := i
		if not merged.has(index):
			scores.clear()
			return scores
		scores.append(merged[index] as Dictionary)
	return scores

func _worker(job: String, index: int) -> int:
	var raw: Variant = _read(job)
	if not raw is Dictionary:
		return 1
	var data: Dictionary = raw as Dictionary
	var agent := Opponent.new(true, 1, false, false)
	if not agent.engine.restore(data["engine"] as Dictionary):
		return 1
	var first := agent.engine.cursor
	var pending := agent.engine.pending_trials.size()
	var count := Value.integer(data["count"], -1)
	var workers := Value.integer(data["workers"], -1)
	if workers < 1 or index < 0 or index >= workers or count < 1 or count > (agent.engine.population.size() - first) * Trial.MATCHES - pending:
		return 1
	var fighter_id := clampi(Value.integer(data.get("fighter", 0), 0), 0, Trial.ROSTER_SIZE - 1)
	var scores: Dictionary = {}
	for i in range(index, count, workers):
		var offset := pending + i
		agent.engine.cursor = first + floori(float(offset) / float(Trial.MATCHES))
		var report := _evaluate(agent, Value.integer(data["seed"], -1), offset % Trial.MATCHES, fighter_id)
		if not Trial.report_valid(report):
			return 1
		scores[i] = report
	return 0 if _write(job + ".%d" % index, scores) else 1
