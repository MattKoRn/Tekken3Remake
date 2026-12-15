extends SceneTree
## godot --headless --path remake --script res://tests/neat_loot_smoke.gd
## Does not construct a NEAT agent or open any neural checkpoint.
const Value = preload("res://core/ai/neat_value.gd")
const Loot = preload("res://app/neat_loot.gd")
var failures := 0

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("LOOT FAIL: " + message)

func _initialize() -> void:
	var loot := Loot.new(42)
	check(loot.gear.size() == 8 and loot.enemy.size() == 8, "eight global slots")
	check(is_zero_approx(Loot.mean_power(loot.gear)), "neutral starter")
	check(loot.offer(4, 10000.0), "huge gear upgrades")
	check(not loot.offer(4, 9999.0), "weaker gear discarded")
	check(loot.gear[4] == 10000.0 and loot.equipped == 1 and loot.discarded == 1, "auto equip")
	check(Loot.suffix(1000) != Loot.suffix(1001), "generated suffixes")
	var preferred := Loot.new(7)
	preferred.offer(0, 2.0, 1)
	preferred.priority = 0
	check(preferred.offer(0, 1.99, 0), "stat priority can prefer specialized gear")
	check(not preferred.offer(0, 1.99, 1), "priority protects equipped item")
	check(Loot.format_power(3000.0).length() > 4, "large formatting")
	check(Loot.elapsed_text(90061) == "1D 01H 01M 01S", "elapsed days hours minutes seconds")
	loot.new_enemy()
	for slot in Loot.SLOTS.size():
		check(absf(loot.enemy[slot] - loot.gear[slot]) < 0.25, "opponent scales against corresponding slot")
	check(Combat.loot_damage(10, 10000000, 0.0) == 655360.0 or is_equal_approx(Combat.loot_damage(10, 10000000, 0.0), 655360.0), "neutral damage")
	check(Combat.loot_damage(10, 10000000, 10000.0) == 10000000.0, "overflow safe damage")
	check(Combat.loot_damage(10, 10000000, -10000.0) == 1.0, "underflow safe damage")
	var report := loot.offline(86400 * 365 * 100)
	check(Value.integer(report["seconds"], -1) == 86400 * 365 * 100, "no offline duration cap")
	check(Value.integer(report["drops"], -1) == Value.integer(report["upgrades"], -1) + Value.integer(report["discarded"], -1), "offline reward accounting")
	check(Value.integer(report["drops"], -1) < Value.integer(report["wins"], -1) / 100, "offline loot is rare")
	check(Value.integer(report["boss_drops"], -1) >= 0 and Value.integer(report["fusions"], -1) >= 0, "offline automation report")
	loot.merge_report(report)
	var snapshot := loot._snapshot()
	var restored := Loot.new(1)
	check(restored._restore(snapshot), "save restore")
	check(restored.gear == loot.gear and restored.gear_affix == loot.gear_affix and restored.pending == loot.pending, "gear and pending report persist")
	restored.acknowledge()
	check(restored.pending.is_empty(), "manual dismissal")
	check(Value.integer(12.0, -1) == 12 and Value.integer("bad", -1) == -1, "strict integer narrowing")
	check(Value.number(12, NAN) == 12.0 and is_nan(Value.number("bad", NAN)), "strict float narrowing")
	var invalid := snapshot.duplicate(true)
	invalid["experience"] = "bad"
	check(not restored._restore(invalid), "reject malformed numeric save without replacing equipment")
	check(restored.gear == loot.gear, "invalid restore leaves gear untouched")
	var legacy := snapshot.duplicate(true)
	legacy["version"] = 1
	var migrated := Loot.new(12)
	check(migrated._restore(legacy), "legacy migration")
	check(migrated.gear == loot.gear and migrated.gear_affix == loot.gear_affix and migrated.pending == loot.pending, "legacy values preserved")
	check(migrated.gear_rarity[0] == 0 and migrated.gear_set[0] == -1, "neutral migration metadata")
	var rpg := Loot.new(8)
	check(rpg.offer(0, 1.0, 0, 4, 33, 0), "legendary affix item")
	check(not rpg.offer(0, 0.5, 0, 1), "salvage weaker loot")
	check(rpg.materials == 2, "salvage materials")
	rpg.add_materials(100)
	var cost := rpg.craft_cost(0)
	var old_power := rpg.gear[0]
	check(rpg.craft(0) and rpg.gear[0] > old_power and rpg.materials == 102 - cost, "craft preserves gear and charges materials")
	check(rpg.offer(1, 1.0, 2, 2, 64, 0), "second set item")
	var bonus := Loot.profile(rpg.gear, rpg.gear_affix, rpg.gear_bonus, rpg.gear_set)
	check(bonus[0] > Loot.stats(rpg.gear, rpg.gear_affix)[0] and bonus[5] > 0 and bonus[6] > 0, "set and combat affixes")
	rpg.boss = true
	rpg.record_result(true)
	check(rpg.boss_wins == 1, "boss win counted")
	rpg.boss = false
	check(rpg.roll_drop(0.0, 2, true), "pity upgrades weakest slot")
	var saved := rpg._snapshot()
	var roundtrip := Loot.new(9)
	check(roundtrip._restore(saved) and roundtrip._snapshot() == saved, "RPG snapshot roundtrip")
	var corrupt := saved.duplicate(true)
	var corrupt_tiers := corrupt["rarities"] as Array
	corrupt_tiers[0] = 99
	check(not roundtrip._restore(corrupt) and roundtrip._snapshot() == saved, "corrupt metadata rejected transactionally")
	check(Value.integer(report["rare_drops"], -1) >= 0 and loot.materials >= 0, "offline RPG rewards")
	var auto := Loot.new(29)
	auto.add_materials(600)
	var initial_power := Loot.mean_power(auto.gear)
	auto.automate()
	check(auto.fused > 0 and auto.materials < 600 and Loot.mean_power(auto.gear) > initial_power, "automatic fusion improves gear")
	var craft_only := Loot.new(30)
	craft_only.add_materials(12)
	craft_only.automate()
	check(craft_only.auto_crafted == 1 and craft_only.materials == 0, "automatic crafting spends exactly once")
	var build := Loot.new(31)
	check(build.offer(0, 1.0, 0, 3, 1, 0), "first set piece")
	check(build.offer(1, 1.0, 2, 3, 4, 0), "second set piece")
	check(not build.offer(1, 1.001, 2, 3, 4, -1), "full build protects active set threshold")
	var promote := Loot.new(32)
	promote.offer(0, 1.0, 0, 2, 33, 0)
	promote.add_materials(promote.fusion_cost(0))
	check(promote.fuse(0) and promote.gear_rarity[0] == 3 and promote.gear_set[0] == 0 and (promote.gear_bonus[0] & 33) == 33, "fusion retains set and affixes")
	var prior_rate := auto.recent_win_rate
	auto.record_result(false)
	check(auto.recent_win_rate < prior_rate and auto.live_drop_chance() >= Loot.LIVE_DROP_CHANCE, "adaptive reward and performance")
	var auto_copy := Loot.new(33)
	check(auto_copy._restore(auto._snapshot()) and auto_copy._snapshot() == auto._snapshot(), "automation counters roundtrip")
	var invalid_auto := auto._snapshot()
	invalid_auto["automation"]["recent_win_rate"] = 2.0
	check(not auto_copy._restore(invalid_auto), "invalid automation rejected")
	var old_rpg := auto._snapshot()
	old_rpg.erase("automation")
	check(auto_copy._restore(old_rpg) and auto_copy.gear == auto.gear and auto_copy.fused == 0, "old RPG snapshot compatible")
	var huge := PackedFloat64Array([1.0e300, 1.0e300, 1.0e300, 1.0e300, 1.0e300, 1.0e300, 1.0e300, 1.0e300])
	check(is_finite(Loot.mean_power(huge)) and is_finite(Loot.stats(huge)[0]), "extreme logarithmic gear stays finite")
	# Regression tests: no real save directory or agent is opened.
	var pity := Loot.new(44)
	for slot in Loot.SLOTS.size():
		pity.gear[slot] = 1.0e20
		pity.gear_rarity[slot] = 6
		pity.gear_bonus[slot] = 127
		pity.gear_set[slot] = 0
	var before_pity := pity.gear[0]
	check(pity.roll_drop(0.0, 2, true) and pity.gear[0] > before_pity and pity.gear_bonus[0] == 127 and pity.gear_set[0] == 0, "pity is representable and preserves max-tier metadata")
	var small := Loot.new(45)
	check(not small.offer(0, 0.00001, 0, 1), "ignore negligible rarity-only swaps")
	check(Loot.count_add(Loot.COUNTER_LIMIT - 1, 100) == Loot.COUNTER_LIMIT, "bounded counter arithmetic")
	var rejected := small._snapshot()
	rejected["pending"] = {"wins": -1}
	check(not small._restore(rejected), "invalid pending report rejected")
	var fractional := small._snapshot()
	fractional["affixes"][0] = 0.5
	check(not small._restore(fractional), "fractional affinity rejected")
	var rng_test := Loot.new(8675309)
	var counts := PackedInt64Array([0, 0, 0, 0, 0, 0, 0])
	for i in 100000:
		counts[rng_test.roll_rarity()] += 1
	for tier in Loot.RARITIES.size():
		var expected := 100000.0 * Loot.RARITY_WEIGHTS[tier]
		check(absf(float(counts[tier]) - expected) < maxf(10.0, 7.0 * sqrt(expected)), "rarity distribution " + Loot.RARITIES[tier])
	# Exercise interrupted-save recovery using a unique test-only directory.
	var test_dir := "user://loot-smoke-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	check(DirAccess.make_dir_absolute(test_dir) == OK, "create isolated loot fixture")
	var test_path := test_dir.path_join(Loot.SAVE_NAME)
	var fixture := Loot.new(46)
	fixture.last_seen = int(Time.get_unix_time_from_system()) + 3600
	check(SaveStore.write_text(test_path, JSON.stringify(fixture._snapshot(), "", true, true)), "write old synthetic save")
	fixture.gear[0] = 2.0
	fixture.pending = {"wins": 10, "drops": 1, "upgrades": 1, "discarded": 0, "after": 2.0}
	var temp := FileAccess.open(test_path + ".tmp", FileAccess.WRITE)
	if temp != null:
		check(temp.store_string(JSON.stringify(fixture._snapshot(), "", true, true)), "write interrupted synthetic save")
		temp.close()
	else:
		check(false, "open interrupted save fixture")
	var recovered := Loot.new(47, test_dir)
	check(not recovered.save_error and recovered.gear[0] == 2.0 and recovered.pending == fixture.pending, "recover complete newer transaction")
	check(not FileAccess.file_exists(test_path + ".tmp"), "temporary transaction finalized")
	var reopened := Loot.new(48, test_dir)
	check(not reopened.save_error and reopened.pending == recovered.pending and reopened.gear == recovered.gear, "reopen does not duplicate pending rewards")
	# Remove only these explicitly named synthetic loot fixtures.
	DirAccess.remove_absolute(test_path + ".tmp")
	DirAccess.remove_absolute(test_path)
	DirAccess.remove_absolute(test_dir)
	var view_script := load("res://presentation/screens/neat_loot_view.gd") as GDScript
	check(view_script != null and view_script.can_instantiate(), "native menu script compiles")
	print("NEAT loot smoke: %d failures" % failures)
	quit(0 if failures == 0 else 1)
