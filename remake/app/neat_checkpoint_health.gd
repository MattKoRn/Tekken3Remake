extends SceneTree
## Read-only inspection. No migration, no gameplay, no checkpoint writes.
const Opponent = preload("res://app/neat_opponent.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var directory := Opponent.save_directory()
	if directory.is_empty():
		printerr("NEAT_HEALTH_BLOCKED: invalid save directory")
		quit(2)
		return
	print("Checkpoint recovery report | " + directory)
	var agent := Opponent.new(false, 1, false, false)
	agent.save_path = directory.path_join(Opponent.ACTIVE_SAVE_NAME)
	agent.persistent = true
	agent._load()
	var names: Array[String] = []
	if DirAccess.dir_exists_absolute(directory):
		for name: String in DirAccess.get_files_at(directory):
			if name.begins_with("neat_population") and name.contains(".dat"):
				names.append(name)
	names.sort_custom(func(a: String, b: String) -> bool:
		var left := FileAccess.get_modified_time(directory.path_join(a))
		var right := FileAccess.get_modified_time(directory.path_join(b))
		return a > b if left == right else left > right)
	print("Preserved checkpoint files: %d" % names.size())
	if not ("--neat-health-only" in OS.get_cmdline_user_args()):
		for i in mini(12, names.size()):
			print("  " + names[i])
		if names.size() > 12:
			print("  ... %d more files (not individually validated)" % (names.size() - 12))
	if not agent.loaded_checkpoint_path.is_empty():
		print("Selected checkpoint: " + agent.loaded_checkpoint_path)
		print("Generation %d | genome cursor %d | pending trials %d | Arcade matches %d" % [agent.engine.generation, agent.engine.cursor, agent.engine.pending_trials.size(), agent.arcade_matches])
	elif names.is_empty():
		print("No legacy shared checkpoint in this folder. Legacy OS user-data migration is checked separately at startup.")
	else:
		print("No compatible checkpoint selected from preserved files.")
		# Unknown revisions or migration leftovers must not be treated as clean.
		agent.persistent = false
	var brains_dir := Opponent.brains_directory(directory)
	var healthy := agent.persistent
	if DirAccess.dir_exists_absolute(brains_dir):
		var selector_path := brains_dir.path_join(Opponent.SELECTOR_SAVE_NAME)
		if FileAccess.file_exists(selector_path) or FileAccess.file_exists(selector_path + ".tmp") or FileAccess.file_exists(selector_path + ".bak") or not Opponent._archive_paths(selector_path).is_empty():
			var sel_probe := Opponent.new(false, 1, false, false)
			sel_probe.persistent = true
			sel_probe._selector_path = selector_path
			sel_probe._selector_persistent = true
			sel_probe._load_selector()
			if not sel_probe.persistent:
				healthy = false
				print("Selector checkpoint conflict: " + selector_path)
			else:
				print("Arcade selector checkpoint OK | matches %d | observations %d" % [sel_probe.arcade_matches, sel_probe.fighter_selector.completed])
		var fighter_files: Array[String] = []
		var seen_fighters: Dictionary = {}
		for fname: String in DirAccess.get_files_at(brains_dir):
			if fname.begins_with("neat_brain_") and fname.contains(".dat"):
				var base := fname.split(".dat")[0] + ".dat"
				if not seen_fighters.has(base):
					seen_fighters[base] = true
					fighter_files.append(base)
		fighter_files.sort()
		print("Per-fighter brains: %d" % fighter_files.size())
		for base_name: String in fighter_files:
			var fpath := brains_dir.path_join(base_name)
			var probe := Opponent.new(false, 1, false, false)
			probe.save_path = fpath
			probe.persistent = true
			probe._load_fighter_checkpoint(fpath)
			if not probe.persistent:
				healthy = false
				print("  CONFLICT: " + base_name)
			elif not ("--neat-health-only" in OS.get_cmdline_user_args()):
				print("  %s | gen %d | cursor %d | pending %d" % [base_name, probe.engine.generation, probe.engine.cursor, probe.engine.pending_trials.size()])
	if healthy:
		print("NEAT_HEALTH_OK: no recovery conflict detected; inspection performed no writes.")
		quit(0)
	else:
		printerr("NEAT_HEALTH_BLOCKED: manual checkpoint review required. All files preserved; training not started.")
		quit(2)
