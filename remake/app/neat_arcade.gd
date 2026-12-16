extends RefCounted
## Offline PlayStation Arcade autoplay. The NEAT policy occupies the human's pad;
## the original COM, ladder, bosses, round logic and transitions remain intact.

const Opponent = preload("res://app/neat_opponent.gd")
const Loot = preload("res://app/neat_loot.gd")
var loot: Loot
const SELECT_FRAMES := 5 * 60
const ROULETTE_INTERVAL := 6
const MAX_CONSECUTIVE_LOSSES := 5
var agent: Opponent
var consecutive_losses := 0
var run_resets := 0
var _abandon_run := false
var rng := RandomNumberGenerator.new()
var _pulse_frame := 0
var _selection := -1
var _selection_frames := 0
var _live := false
var _was_fight := false
var _last_load := -1
var _last_pick := -1
var _roster := PackedInt32Array()
var _vs_pick_done := false
var _level := 0
var _group := 0
const WATCHDOG_WARN_STEPS := 18000
const WATCHDOG_STOP_STEPS := 72000
var watchdog_steps := 0
var watchdog_warned := false
var watchdog_state := -1
var watchdog_sub := -1
var watchdog_dwell := 0
var watchdog_paused := 0
var watchdog_diagnostic := ""
var watchdog_stop_logged := false
const PHASE_STOP_STEPS := 18000
const HEALTH_SAMPLE_STEPS := 60
var watchdog_load := -1
var watchdog_phase_blocked := false
const HEALTH_QUIET_LIMIT := 120
var active_match_steps := 0
var health_unchanged_seconds := 0
var health_last_player := -1
var health_last_enemy := -1
var health_warned := false

static func health_fraction(current: int, maximum: int) -> float:
	return clampf(float(current) / float(maximum), 0.0, 1.0) if maximum > 0 else NAN

static func health_quiet_next(seconds: int, changed: bool) -> int:
	return 0 if changed else mini(HEALTH_QUIET_LIMIT, seconds + 1)

func reset_health_monitor() -> void:
	health_unchanged_seconds = 0
	health_last_player = -1
	health_last_enemy = -1
	health_warned = false

func sample_health(g: GameFlow) -> void:
	if g.fight.fighters.size() < 2:
		return
	var player := g.fight.fighters[0]
	var enemy := g.fight.fighters[1]
	var changed := player.health != health_last_player or enemy.health != health_last_enemy
	health_last_player = player.health
	health_last_enemy = enemy.health
	health_unchanged_seconds = health_quiet_next(health_unchanged_seconds, changed)
	if health_unchanged_seconds >= HEALTH_QUIET_LIMIT and not health_warned:
		health_warned = true
		Log.warning("NEAT Arcade: no sampled HP change for 120 active fight seconds | " + watchdog_details(g))

static func watchdog_dwell_next(dwell: int, changed: bool, paused: bool) -> int:
	if changed:
		return 0
	return dwell if paused else mini(WATCHDOG_STOP_STEPS, dwell + 1)

func watchdog_details(g: GameFlow) -> String:
	var hp := ""
	if g.state == GameFlow.State.FIGHT and g.fight.fighters.size() >= 2:
		hp = " hp %d/%d result %d" % [g.fight.fighters[0].health, g.fight.fighters[1].health, g.fight.match_result]
	return "state %d/%d dwell %d sec active %d sec paused %d sec loads %d stage %d%s" % [
		g.state, g.sub, watchdog_dwell / 60, watchdog_steps / 60, watchdog_paused / 60,
		g.sim.loads, g.region.fight_index + 1, hp]

static func watchdog_next(steps: int, completed: bool, paused: bool) -> int:
	if completed:
		return 0
	return steps if paused else mini(WATCHDOG_STOP_STEPS, steps + 1)

static func next_consecutive_losses(current: int, won: bool) -> int:
	return 0 if won else mini(MAX_CONSECUTIVE_LOSSES, current + 1)

static func should_restart_run(losses: int) -> bool:
	return losses >= MAX_CONSECUTIVE_LOSSES

func watchdog_stalled() -> bool:
	return watchdog_steps >= WATCHDOG_STOP_STEPS or watchdog_phase_blocked

func _init(seed_value: int, persistent: bool) -> void:
	agent = Opponent.new(true, seed_value, persistent)
	agent.side = 0
	agent.arcade_training = true
	loot = Loot.new(seed_value, Opponent.save_directory() if agent.persistent else "")
	rng.seed = seed_value ^ 0xACAD
	# Older checkpoints already contain learned weights, but no curriculum history.
	agent.arcade_difficulty = agent.initial_arcade_difficulty()

func _pulse(word: int) -> int:
	return word if _pulse_frame % 12 == 0 else 0

## One equal-probability entry per unlocked fighter, not per grid position.
## Exclude the previous confirmed fighter when possible, but never lock out
## selection when the grid has only one valid fighter.
static func pick_cell(keys: PackedInt32Array, excluded_key: int, random: RandomNumberGenerator) -> int:
	var cells: Array[int] = []
	var alternate: Array[int] = []
	var seen: Array[int] = []
	for i in keys.size():
		var key := keys[i]
		if key < 0 or key >= CharacterSelect.NO_CELL or seen.has(key):
			continue
		seen.append(key)
		cells.append(i)
		if key != excluded_key:
			alternate.append(i)
	if not alternate.is_empty():
		cells = alternate
	return -1 if cells.is_empty() else cells[random.randi_range(0, cells.size() - 1)]

func _choose_cell(g: GameFlow, excluded_key: int) -> int:
	var keys := PackedInt32Array()
	for i in CharacterSelect.CELL_COUNT:
		keys.append(g.select.cell_key(i))
	return pick_cell(keys, excluded_key, rng)

## Capture the real selectable roster, including unlocks and excluding empty cells.
func _remember_roster(g: GameFlow) -> void:
	_roster.clear()
	for i in CharacterSelect.CELL_COUNT:
		var key := g.select.cell_key(i)
		if key >= 0 and key < CharacterSelect.NO_CELL and not _roster.has(key):
			_roster.append(key)

## VS substate zero precedes portrait setup and fighter loading. The original
## ladder has now revealed the real CPU; its characters/order are not regenerated.
func _pick_for_enemy(g: GameFlow) -> void:
	if _vs_pick_done or g.region.human_count != 1 or g.region.human_index != agent.side or _roster.is_empty():
		return
	_vs_pick_done = true
	var own := agent.side
	var enemy := g.globals.player_char[1 - own]
	var params := com_parameters(agent.arcade_difficulty, g.region.fight_index)
	var d := float(params.x * 10 + params.y) / 29.0
	var chosen := agent.choose_arcade_fighter(_roster, enemy, d)
	if chosen < 0:
		return
	var old := g.globals.player_char[own]
	if old != chosen:
		g.globals.player_char[own] = chosen
		g.globals.player_costume[own] = 0
	# Preserve the CPU's assigned character and costume; change only ours in a mirror.
	if chosen == enemy and g.globals.player_costume[own] == g.globals.player_costume[1 - own]:
		g.globals.player_costume[own] = Opponents.costume_after_clash(g.globals.player_costume[own])
	g.globals.player_keep[own] = 1
	_last_pick = chosen
	agent.select_fighter_brain(chosen)
	var estimate := agent.fighter_selector.predict(chosen, enemy, d, agent.engine.matchup_stats)
	Log.info("NEAT Arcade: matchup pick %d (%s) vs %d | predicted outcome %.1f%% | observations %d" % [chosen, Opponent.fighter_slug(chosen), enemy, estimate * 100.0, agent.fighter_selector.experience(chosen, enemy, d)])

func _highlight(g: GameFlow, cell: int) -> void:
	if cell < 0:
		return
	var moved := g.select.r32(0, CharacterSelect.R_CELL) != cell
	g.select.w32(0, CharacterSelect.R_CELL, cell)
	g.select.w32(0, CharacterSelect.R_KEY, g.select.cell_key(cell))
	g.select.w32(0, CharacterSelect.R_COSTUME, 0)
	if moved:
		g.select.ctx.put32(0xC, 2)
		g.sound(CharacterSelect.SOUND_MOVE)

func _reset_selection() -> void:
	_selection = -1
	_selection_frames = 0

static func com_parameters(difficulty: float, stage: int) -> Vector2i:
	var d := clampf(difficulty, 0.0, 1.0)
	return Vector2i(mini(2, floori(d * 3.0)), clampi(roundi(d * 7.0) + clampi(stage / 3, 0, 2), 0, 9))

func _apply_com(g: GameFlow) -> void:
	# The real CPU tables have difficulty groups 0..2 and levels 0..9.
	var params := com_parameters(agent.arcade_difficulty, g.region.fight_index)
	_group = params.x
	_level = params.y
	g.fight.ai_difficulty = _group
	g.fight.ai_level = _level

func pads(g: GameFlow, physical: PackedInt32Array) -> PackedInt32Array:
	loot.heartbeat()
	_pulse_frame += 1
	_was_fight = false
	if g.state != GameFlow.State.VS:
		_vs_pick_done = false
	# Human intervention can pause/resume an active match; never let player 2 join.
	if g.state == GameFlow.State.FIGHT and g.sub == MatchFlow.Sub.FIGHT and (g.pause_menu_open() or g.fight.paused_player != 0):
		return PackedInt32Array([physical[0], 0])
	var word := 0
	match g.state:
		GameFlow.State.TITLE, GameFlow.State.ENBU, GameFlow.State.RANKING, GameFlow.State.ENDING:
			word = _pulse(PadState.START)
		GameFlow.State.MENU:
			_live = false
			_reset_selection()
			if _abandon_run:
				run_resets += 1
			consecutive_losses = 0
			_abandon_run = false
			if g.sub == 1:
				for i in g.menu.entries.size():
					if g.menu.entries[i].entry.mode == GameMode.ARCADE:
						g.progress.menu_cursor = i
						break
				g.progress.quick_select = 0
				g.progress.character_change = 1
				g.progress.round_time = 2
				g.progress.fight_count = 1
				word = _pulse(PadState.START)
		GameFlow.State.SELECT:
			if g.region.mode == GameMode.ARCADE and g.sub == 1:
				if g.select.r32(0, CharacterSelect.R_STATE) == CharacterSelect.CHOOSING:
					# Spend five full seconds rolling the highlight before confirming.
					# The final draw is independent of the visual roulette.
					if _selection_frames < SELECT_FRAMES:
						if _selection_frames % ROULETTE_INTERVAL == 0:
							var current_key := g.select.r32(0, CharacterSelect.R_KEY)
							_selection = _choose_cell(g, current_key)
							_highlight(g, _selection)
						_selection_frames += 1
					else:
						_remember_roster(g)
						_selection = _choose_cell(g, -1)
						if _selection >= 0:
							_highlight(g, _selection)
							_last_pick = g.select.cell_key(_selection)
							Log.info("NEAT Arcade: provisional menu fighter %d; final pick follows once opponent is known" % _last_pick)
							word = PadState.SQUARE
				else:
					word = _pulse(PadState.START)
			elif g.sub == 0:
				_reset_selection()
		GameFlow.State.VS:
			if g.region.mode == GameMode.ARCADE and g.sub == 0:
				_pick_for_enemy(g)
		GameFlow.State.FIGHT:
			if g.region.mode != GameMode.ARCADE:
				word = _pulse(PadState.START)
			else:
				match g.sub:
					MatchFlow.Sub.ROUND_START:
						_apply_com(g)
						if not _live:
							if g.fight.fighters.size() > agent.side:
								agent.select_fighter_brain(g.fight.fighters[agent.side].char_id)
							agent.begin_match()
							loot.new_enemy(g.region.fight_index)
							loot.reset_combat_totals(g.fight)
							active_match_steps = 0
							reset_health_monitor()
							_live = true
						# Reapply on round starts, including True Ogre fresh fight state.
						if watchdog_sub != g.sub or _last_load != g.sim.loads or g.fight.loot_attack.size() != 2:
							loot.apply_profile(g.fight)
						if _last_load != g.sim.loads:
							_last_load = g.sim.loads
							Log.info("NEAT Arcade: stage %d, COM group %d level %d | equipped %s vs enemy %s | HP %d/%d" % [g.region.fight_index + 1, _group, _level, Loot.format_power(Loot.mean_power(loot.gear)), Loot.format_power(Loot.mean_power(loot.enemy)), g.fight.fighters[0].health_max, g.fight.fighters[1].health_max])
					MatchFlow.Sub.FIGHT:
						_was_fight = _live
						if _live and g.fight.round_state == RoundState.FIGHT:
							active_match_steps = mini(WATCHDOG_STOP_STEPS, active_match_steps + 1)
							if active_match_steps % HEALTH_SAMPLE_STEPS == 0:
								sample_health(g)
						loot.regenerate(g.fight)
						word = agent.pad(g.fight)
						if g.fight.round_state > RoundState.FIGHT:
							word = _pulse(PadState.START)
						if physical[0] & PadState.START:
							word = PadState.START
					MatchFlow.Sub.CONTINUE_START, MatchFlow.Sub.CONTINUE:
						if _abandon_run:
							# Decline continue after repeated defeats to reach Game Over
							# and start a fresh Arcade run from stage 1.
							word = _pulse(PadState.CROSS)
						else:
							# The original Continue path returns to character select when
							# character_change is set, retaining the current ladder stage.
							g.region.character_change = 1
							word = _pulse(PadState.START)
					MatchFlow.Sub.OGRE:
						word = _pulse(PadState.START)
	# Use the standard physical pad mapping; the automated session has its own fresh card.
	return PackedInt32Array([word, 0])

## Refresh after manual crafting in a paused equipment window without refilling HP.
func refresh_loot_profile(g: GameFlow) -> void:
	if _live and g.state == GameFlow.State.FIGHT and g.region.mode == GameMode.ARCADE and g.sub == MatchFlow.Sub.FIGHT:
		loot.apply_profile(g.fight)

func after_step(g: GameFlow, _prior_sub: int, _prior_state: int) -> void:
	var completed := false
	if _was_fight:
		agent.observe(g.fight)
		# Ordinary round transitions keep the same genome. Ogre's transformation
		# is also a continuation, not a completed match.
		var ended := g.state != GameFlow.State.FIGHT or g.sub in [
			MatchFlow.Sub.NEXT_FIGHT, MatchFlow.Sub.CONTINUE_START, MatchFlow.Sub.GAME_OVER_START]
		if ended and g.fight.match_result != 0:
			var won := g.fight.match_result == agent.side + 1
			if g.fight.fighters.size() >= 2:
				var player := g.fight.fighters[0]
				var enemy := g.fight.fighters[1]
				loot.observe_combat(health_fraction(player.health, player.health_max), health_fraction(enemy.health, enemy.health_max))
			completed = agent.finish(g.fight)
			if completed:
				consecutive_losses = next_consecutive_losses(consecutive_losses, won)
				if should_restart_run(consecutive_losses):
					_abandon_run = true
					Log.info("NEAT Arcade: anti-stuck triggered after %d consecutive defeats on stage %d; starting a new Arcade run" % [consecutive_losses, g.region.fight_index + 1])
			if completed and (agent.persistent or (loot.path.is_empty() and not loot.save_error)):
				loot.record_result(won, maxf(1.0, float(active_match_steps) / 60.0))
			_live = false
		elif g.state != GameFlow.State.FIGHT or g.sub == MatchFlow.Sub.EXIT:
			_live = false
	var paused := g.state == GameFlow.State.FIGHT and (g.pause_menu_open() or g.fight.paused_player != 0)
	watchdog_steps = watchdog_next(watchdog_steps, completed, paused)
	var changed := watchdog_state != int(g.state) or watchdog_sub != g.sub or watchdog_load != g.sim.loads or completed
	watchdog_load = g.sim.loads
	watchdog_dwell = watchdog_dwell_next(watchdog_dwell, changed, paused)
	watchdog_state = int(g.state)
	watchdog_sub = g.sub
	# Early recovery is limited to non-combat transitions; quiet fights alone never restart.
	var transition := g.state in [GameFlow.State.TITLE, GameFlow.State.MENU, GameFlow.State.SELECT] or (g.state == GameFlow.State.FIGHT and g.sub in [MatchFlow.Sub.CONTINUE_START, MatchFlow.Sub.CONTINUE])
	watchdog_phase_blocked = transition and not paused and watchdog_dwell >= PHASE_STOP_STEPS
	if paused:
		watchdog_paused = mini(WATCHDOG_STOP_STEPS, watchdog_paused + 1)
	if completed:
		watchdog_warned = false
		watchdog_stop_logged = false
		watchdog_paused = 0
		watchdog_diagnostic = ""
		reset_health_monitor()
	elif watchdog_steps >= WATCHDOG_WARN_STEPS and not watchdog_warned:
		watchdog_warned = true
		watchdog_diagnostic = watchdog_details(g)
		Log.warning("NEAT Arcade: watchdog warning | " + watchdog_diagnostic)
	if watchdog_stalled() and not watchdog_stop_logged:
		watchdog_stop_logged = true
		watchdog_diagnostic = ("transition stalled | " if watchdog_phase_blocked else "match stalled | ") + watchdog_details(g)
		Log.warning("NEAT Arcade: watchdog stop | " + watchdog_diagnostic)
	# MatchFlow's True Ogre setup loads fresh CPU parameters on the next round.
	if g.state == GameFlow.State.FIGHT and g.region.mode == GameMode.ARCADE and g.sub == MatchFlow.Sub.ROUND_START:
		_apply_com(g)

func status() -> String:
	return agent.status() + " | group %d level %d | defeats %d/%d | resets %d | loot %s | mats %d | auto craft %d | fusion %d | win %.0f%%" % [_group, _level, consecutive_losses, MAX_CONSECUTIVE_LOSSES, run_resets, Loot.format_power(Loot.mean_power(loot.gear)), loot.materials, loot.auto_crafted, loot.fused, loot.recent_win_rate * 100.0] + " | build " + loot.strategy_name() + " | boss %.0f%% (%d)" % [loot.boss_win_rate * 100.0, loot.boss_matches] + " | cost %.0f%%" % (loot.economy_factor() * 100.0) + " | reforge %d | pity %d/%d | loss %d | assist %+.2f" % [loot.reforged, loot.dry_wins, loot.pity_target(), loot.loss_streak, loot.combat_assist()] + (" | HEALTH CHECK" if health_warned else "") + (" | WATCHDOG " + watchdog_diagnostic if watchdog_warned else "") + (" | " + loot.reward_summary if not loot.reward_summary.is_empty() else "")
