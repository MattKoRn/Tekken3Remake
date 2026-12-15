extends SceneTree
## Exactly the visible Arcade policy and GameFlow, without UI, rendering,
## audio presentation. Simulation runs at normal 60 Hz. No original card writes.
const Arcade = preload("res://app/neat_arcade.gd")
const RealtimeClock = preload("res://app/neat_realtime_clock.gd")

func _initialize() -> void:
	_run.call_deferred()

func _option(args: PackedStringArray, key: String, fallback: String) -> String:
	for arg in args:
		if arg.begins_with(key + "="):
			return arg.substr(key.length() + 1)
	return fallback

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var assets := root.get_node_or_null(^"Assets") as AssetCatalog
	if assets == null or not assets.is_available() or assets.arcade_only():
		printerr("NEAT Arcade: converted PlayStation assets required")
		quit(2)
		return
	var seed_text := _option(args, "--seed", "")
	var seed_value := Time.get_ticks_usec() & 0x7FFFFFFF if seed_text.is_empty() else seed_text.to_int() & 0x7FFFFFFF
	var limit := maxi(0, _option(args, "--matches", "0").to_int())
	var content := FightContent.load_from(AssetCatalog.ROOT)
	var data := FlowData.load_from(AssetCatalog.ROOT.path_join("tables/flow.json"))
	var flow := GameFlow.new(content, data, RuleSet.original(), seed_value)
	flow.movies_available = false
	flow.theater.music_available = false
	var card := ProgressCard.new()
	card.defaults = flow.progress.save_data()
	card.reads = false
	card.writes = false
	card.auto_save_default = false
	card.unlock_all = true
	card.fresh_progress(flow.progress)
	flow.card_loader = card.read
	flow.options.save_writer = card.write
	var arcade := Arcade.new(seed_value, not ("--neat-fresh" in args))
	if not arcade.agent.persistent and not ("--neat-fresh" in args):
		printerr("NEAT Arcade: cannot persist neural checkpoints")
		quit(2)
		return
	if arcade.loot.save_error:
		printerr("NEAT Arcade: loot persistence unsafe; stopping")
		quit(2)
		return
	if not arcade.loot.pending.is_empty():
		print("NEAT offline rewards (saved for manual dismissal in graphical mode): ", arcade.loot.pending)
	var physical := PackedInt32Array([0, 0])
	var initial := arcade.agent.arcade_matches
	var last := initial
	var start := Time.get_ticks_msec()
	var clock := RealtimeClock.new()
	var stop_path := _option(args, "--neat-stop-file", "")
	var stop_check := 0
	print("NEAT headless Arcade autoplay | normal speed (60 Hz) | " + arcade.status())
	while limit == 0 or arcade.agent.arcade_matches - initial < limit:
		if not stop_path.is_empty() and Time.get_ticks_msec() >= stop_check:
			stop_check = Time.get_ticks_msec() + 1000
			if FileAccess.file_exists(stop_path):
				print("NEAT Arcade: graceful stop requested")
				break
		clock.wait_for_step()
		var prior_state := int(flow.state)
		var prior_sub := flow.sub
		var pads := arcade.pads(flow, physical)
		flow.step(pads)
		arcade.after_step(flow, prior_sub, prior_state)
		if arcade.loot.save_error or (not arcade.agent.persistent and not ("--neat-fresh" in args)):
			printerr("NEAT Arcade: persistence unsafe; stopping")
			quit(2)
			return
		if arcade.agent.arcade_matches != last:
			last = arcade.agent.arcade_matches
			print("%s | %.2f matches/min" % [arcade.status(), float(last - initial) * 60000.0 / maxf(1.0, float(Time.get_ticks_msec() - start))])
			if limit > 0 and last - initial >= limit:
				arcade.loot.heartbeat(true)
				quit(2 if arcade.loot.save_error else 0)
				return
		if flow.quit_requested:
			arcade.loot.heartbeat(true)
			quit(2 if arcade.loot.save_error else 0)
			return
		if arcade.watchdog_stalled():
			printerr("NEAT Arcade stopped without completing a match | " + arcade.watchdog_details(flow))
			arcade.loot.heartbeat(true)
			quit(2 if arcade.loot.save_error else 1)
			return
		await process_frame
	arcade.loot.heartbeat(true)
	quit(2 if arcade.loot.save_error else 0)
