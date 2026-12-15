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
	for power in loot.enemy:
		check(absf(power - Loot.mean_power(loot.gear)) < 0.5, "opponent scales with average")
	check(Combat.loot_damage(10, 10000000, 0.0) == 655360.0 or is_equal_approx(Combat.loot_damage(10, 10000000, 0.0), 655360.0), "neutral damage")
	check(Combat.loot_damage(10, 10000000, 10000.0) == 10000000.0, "overflow safe damage")
	check(Combat.loot_damage(10, 10000000, -10000.0) == 1.0, "underflow safe damage")
	var report := loot.offline(86400 * 365 * 100)
	check(Value.integer(report["seconds"], -1) == 86400 * 365 * 100, "no offline duration cap")
	check(Value.integer(report["drops"], -1) == Value.integer(report["upgrades"], -1) + Value.integer(report["discarded"], -1), "offline reward accounting")
	check(Value.integer(report["drops"], -1) < Value.integer(report["wins"], -1) / 100, "offline loot is rare")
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
	var view_script := load("res://presentation/screens/neat_loot_view.gd") as GDScript
	check(view_script != null and view_script.can_instantiate(), "native menu script compiles")
	print("NEAT loot smoke: %d failures" % failures)
	quit(0 if failures == 0 else 1)
