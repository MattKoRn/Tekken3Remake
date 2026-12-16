extends SceneTree
## godot --headless --path remake --script res://tests/neat_loot_smoke.gd
## Does not construct a NEAT agent or open any neural checkpoint.
const Value = preload("res://core/ai/neat_value.gd")
const Loot = preload("res://app/neat_loot.gd")
const Arcade = preload("res://app/neat_arcade.gd")
var failures := 0

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("LOOT FAIL: " + message)

func _initialize() -> void:
	# --script compiles before autoload identifiers exist. Defer UI loading until
	# the project autoloads (including Settings) have been initialized.
	_run.call_deferred()

func _run() -> void:
	# Lifetime XP derives levels without a save migration or brain access.
	check(Loot.rpg_level(-1.0) == 1.0, "new RPG begins at level one")
	check(Loot.rpg_level(Loot.log10(99.0)) == 1.0 and Loot.rpg_level(2.0) == 2.0, "level two at 100 XP")
	check(Loot.rpg_level(Loot.log10(210.0)) == 3.0, "level three at 210 XP")
	check(Loot.rpg_level(1000.0) > 10000.0 and is_finite(Loot.rpg_level_power(1.0e300)), "RPG level and enemy power have no gameplay cap")
	check(Loot.rpg_level_text(1.0e300).length() > 0, "extreme level display is safe")
	var level_low := Loot.new(9201)
	var level_high := Loot.new(9201)
	level_low.quiet = true
	level_high.quiet = true
	level_high.experience = 5.0
	var low_scale := Loot.rpg_level_power(level_low.experience)
	var high_scale := Loot.rpg_level_power(level_high.experience)
	check(high_scale > low_scale and level_high.offline_enemy_power(0, high_scale) > level_low.offline_enemy_power(0, low_scale), "offline enemies scale by RPG level")
	check(level_high.offline_win_probability() < level_low.offline_win_probability(), "same gear faces tougher enemies at higher levels")
	check(level_high.offline_enemy_power(9, high_scale) > level_high.offline_enemy_power(0, high_scale), "random difficulty bands increase enemy power")
	check(level_high.offline_reward_base(9, high_scale) > level_high.offline_reward_base(0, high_scale) and level_high.offline_reward_base(0, high_scale) > level_low.offline_reward_base(0, low_scale), "loot power increases with level and difficulty")
	var stage_weights := level_low.offline_win_weights(low_scale)
	var stage_counts := PackedInt32Array()
	stage_counts.resize(10)
	for draw in 1000:
		stage_counts[level_low.offline_reward_stage(stage_weights)] += 1
	check(stage_counts[0] > stage_counts[9] and stage_counts[9] > 0, "reward difficulty RNG favors more frequently defeated enemies")
	# Batch maxima must consider both difficulty and the random power factor.
	var single_sampler := Loot.new(9701)
	var batch_sampler := Loot.new(9701)
	var bands := PackedFloat64Array([1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0])
	var single_total := 0.0
	var batch_total := 0.0
	var high_bound := batch_sampler.offline_reward_base(9, 0.0) + Loot.log10(1.4)
	for draw in 128:
		single_total += single_sampler.offline_group_power(bands, 0.0, 0.0, 0, 1)
		var maximum := batch_sampler.offline_group_power(bands, 0.0, 0.0, 0, 64)
		check(maximum <= high_bound + 0.00000001, "offline maximum cannot exceed actual reward support")
		batch_total += maximum
	check(batch_total > single_total + 30.0, "large batches capture harder victories as well as higher factors")
	var one_band := PackedFloat64Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0])
	var extreme_maximum := batch_sampler.offline_group_power(one_band, 2.0, 0.75, 5, 1000)
	var extreme_upper := batch_sampler.offline_reward_base(9, 2.0) + 0.75 + Loot.log10(1.4 * Loot.RARITY_FACTORS[5])
	check(extreme_maximum <= extreme_upper + 0.00000001 and extreme_maximum > extreme_upper - 0.02, "single-band world boss maximum respects power and rarity")
	var level_copy := Loot.new(9202)
	check(level_copy._restore(level_high._snapshot()) and level_copy.experience == level_high.experience and Loot.rpg_level(level_copy.experience) == Loot.rpg_level(level_high.experience), "existing XP and derived level survive restore")
	var no_win_xp := Loot.new(9203)
	no_win_xp.quiet = true
	no_win_xp.offline_penalty_remaining = 300
	var no_win_report := no_win_xp.offline(299)
	check(no_win_xp.experience == -1.0 and Value.number(no_win_report["xp"], 0.0) == -1.0, "loss cooldown cannot grant XP")
	var level_report := level_low.offline(86400 * 30)
	check(Value.number(level_report["xp_before"], NAN) == -1.0 and Value.number(level_report["xp_after"], NAN) == level_low.experience and level_low.experience > 0.0, "offline report records XP and level progression")
	level_low.merge_report(level_report)
	var next_level_report := level_low.offline(86400 * 30)
	level_low.merge_report(next_level_report)
	check(Value.number(level_low.pending["xp_before"], NAN) == -1.0 and Value.number(level_low.pending["xp_after"], NAN) == level_low.experience, "merged report retains first and last XP")
	# Equipment levels are derived from power; no item migration or ceiling.
	check(Loot.item_level_text(0.0) == "1" and Loot.item_level_text(0.25) == "11", "item level tracks log power")
	check(Loot.item_level_text(1000.0) == "40001" and Loot.item_level_text(1.0e300).length() > 0, "uncapped item levels format safely")
	check(Loot.power_change_text(1.0, 1.0) == "UNCHANGED", "neutral offline power is not displayed as a gain")
	check(Loot.power_change_text(0.0, Loot.log10(2.0)) == "2.00X" and Loot.power_change_text(Loot.log10(2.0), 0.0) == "1/2.00X", "offline power changes use true multiplicative ratios")
	check(Loot.power_change_text(0.0, Loot.log10(1.001)) == "+0.10%" and Loot.power_change_text(0.0, Loot.log10(0.999)) == "-0.10%", "small power changes use signed percentages")
	check(Loot.power_change_text(0.0, 1.0e-10) == "+<0.01%" and Loot.power_change_text(0.0, -1.0e-10) == "-<0.01%", "tiny representable changes are not mislabeled unchanged")
	check(Loot.power_change_text(0.0, INF) == "?", "nonfinite power change remains unknown")
	var signature := Loot.new(9301)
	signature.quiet = true
	var basic_mask := (1 << Loot.BASE_AFFIX_COUNT) - 1
	for tier in Loot.RARITIES.size():
		for draw in 40:
			var mask := signature.roll_player_bonus(tier)
			var expected := 0 if tier < 4 else (1 if tier == 4 else 2)
			check(Loot._bit_count(mask & ~basic_mask) == expected, "signature affixes only roll on Legendary+")
	var plain := Loot.profile(signature.gear, signature.gear_affix, signature.gear_bonus, signature.gear_set)
	check(not signature.offer(0, 1.0, 0, 3, 1 << 7), "Epic cannot equip a signature affix")
	signature.gear_bonus[0] = (1 << 7) | (1 << 8) | (1 << 9) | (1 << 10)
	signature.gear_rarity[0] = 6
	var enhanced := Loot.profile(signature.gear, signature.gear_affix, signature.gear_bonus, signature.gear_set)
	for stat in enhanced.size():
		check(enhanced[stat] > plain[stat], "signature affixes improve existing combat stats")
	var sig_restore := Loot.new(9302)
	check(sig_restore._restore(signature._snapshot()) and sig_restore.gear_bonus == signature.gear_bonus, "signature masks persist")
	var bad_sig := signature._snapshot()
	bad_sig["rarities"][0] = 3
	check(not sig_restore._restore(bad_sig) and sig_restore.gear_bonus == signature.gear_bonus, "invalid low-tier signature rejected")
	var boss_model := Loot.new(9303)
	boss_model.quiet = true
	var normal_weights := boss_model.offline_win_weights(0.0)
	var elite_weights := boss_model.offline_win_weights(0.0, Loot.OFFLINE_ELITE_POWER)
	var world_weights := boss_model.offline_win_weights(0.0, Loot.OFFLINE_WORLD_POWER)
	check(Loot.offline_weight_sum(normal_weights) > Loot.offline_weight_sum(elite_weights) and Loot.offline_weight_sum(elite_weights) > Loot.offline_weight_sum(world_weights), "boss classes face tougher odds")
	var boss_claim := boss_model.offline(86400 * 365 * 100)
	var elite_wins := Value.integer(boss_claim["elite_wins"], -1)
	var world_wins := Value.integer(boss_claim["world_wins"], -1)
	var elite_losses := Value.integer(boss_claim["elite_losses"], -1)
	var world_losses := Value.integer(boss_claim["world_losses"], -1)
	check(elite_wins > world_wins and world_wins > 0 and elite_losses > world_losses and world_losses > 0, "rare offline boss wins and losses")
	check(elite_wins + world_wins == Value.integer(boss_claim["boss_drops"], -1) and elite_wins + world_wins <= Value.integer(boss_claim["wins"], 0), "one guaranteed boss reward per boss victory")
	check(boss_model.rarity_drops[5] + boss_model.rarity_drops[6] >= world_wins, "world boss rarity floor")
	check(Value.integer(boss_claim["losses"], 0) >= elite_losses + world_losses and Value.integer(boss_claim["penalty_seconds"], 0) == Value.integer(boss_claim["losses"], 0) * 300, "boss defeats share the exact cooldown")
	boss_model.merge_report(boss_claim)
	var boss_copy := Loot.new(9304)
	check(boss_copy._restore(boss_model._snapshot()) and boss_copy.offline_elite_wins == elite_wins and boss_copy.offline_world_wins == world_wins and boss_copy.pending == boss_model.pending, "boss lifetime counts and report persist")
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
	loot.new_enemy(0)
	check(loot.enemy[4] < 1.0 and loot.gear[4] == 10000.0, "early opponent no longer mirrors huge gear")
	check(Combat.loot_damage(10, 10000000, 0.0) == 655360.0 or is_equal_approx(Combat.loot_damage(10, 10000000, 0.0), 655360.0), "neutral damage")
	check(Combat.loot_damage(10, 10000000, 10000.0) == 10000000.0, "overflow safe damage")
	check(Combat.loot_damage(10, 10000000, -10000.0) == 1.0, "underflow safe damage")
	var report := loot.offline(86400 * 365 * 100)
	check(Value.integer(report["seconds"], -1) == 86400 * 365 * 100, "no offline duration cap")
	check(Value.integer(report["drops"], -1) == Value.integer(report["upgrades"], -1) + Value.integer(report["discarded"], -1), "offline reward accounting")
	var report_wins := Value.number(report["wins"], 0.0)
	var report_drops := Value.number(report["drops"], -1.0)
	var drop_frequency := report_drops / maxf(1.0, report_wins)
	check(report_wins > 0.0 and drop_frequency > 0.02 and drop_frequency < 0.045, "offline drop frequency follows revised odds")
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
	check(rpg.spending_samples == 1 and rpg.spend_ema > 0.0, "manual craft records real spending")
	var starter_salvage := Loot.new(9500)
	starter_salvage.quiet = true
	check(starter_salvage.offer(0, 1.0) and starter_salvage.materials == 0, "bare starter slot grants no phantom salvage")
	starter_salvage.gear_set[1] = 0
	check(starter_salvage.offer(1, 1.0) and starter_salvage.materials == 1, "displaced zero-power set item credits salvage")
	check(rpg.offer(1, 1.0, 2, 2, 64, 0), "second set item")
	var bonus := Loot.profile(rpg.gear, rpg.gear_affix, rpg.gear_bonus, rpg.gear_set)
	check(bonus[0] > Loot.stats(rpg.gear, rpg.gear_affix)[0] and bonus[5] > 0 and bonus[6] > 0, "set and combat affixes")
	rpg.boss = true
	rpg.record_result(true)
	check(rpg.boss_wins == 1, "boss win counted")
	# In-memory regressions: no neural agent, checkpoint or real save directory.
	var first_drop := Loot.new(8001)
	first_drop.quiet = true
	first_drop.record_result(true, 60.0)
	check(first_drop.rarity_drops[0] + first_drop.rarity_drops[1] + first_drop.rarity_drops[2] + first_drop.rarity_drops[3] + first_drop.rarity_drops[4] + first_drop.rarity_drops[5] + first_drop.rarity_drops[6] >= 1, "first real victory yields a drop")
	check(first_drop.reward_summary.begins_with("WIN |") and first_drop.reward_summary.contains(" | LV "), "reward summary shows outcome and XP progress with a drop")
	var loss_summary := Loot.new(9034)
	loss_summary.quiet = true
	loss_summary.boss = true
	loss_summary.add_materials(12)
	loss_summary.record_result(false, 60.0)
	check(loss_summary.reward_summary.begins_with("BOSS LOSS |") and loss_summary.crafted == 1 and not loss_summary.reward_summary.contains(" | LV "), "loss summary identifies outcome even when automation spends")
	check(loss_summary.reward_summary.contains("MATS +0/-12"), "spending-only summary shows actual material flow")
	var relief_spend := Loot.new(9970)
	relief_spend.quiet = true
	relief_spend.loss_streak = Loot.DROUGHT_INTERVAL - 1
	relief_spend.add_materials(11)
	relief_spend.record_result(false, 60.0)
	check(relief_spend.materials == 0 and relief_spend.drought_materials == 1 and relief_spend.auto_crafted == 1, "loss relief can be immediately reinvested")
	check(relief_spend.reward_summary.contains("MATS +1/-12") and relief_spend.spending_samples == 1, "summary separates credited relief from automatic spending")
	var full_bank := Loot.new(9971)
	full_bank.quiet = true
	full_bank.materials = Loot.MATERIAL_LIMIT
	full_bank.gear.fill(1.0e20)
	full_bank.gear_rarity.fill(6)
	full_bank.gear_bonus.fill(2047)
	full_bank.loss_streak = Loot.DROUGHT_INTERVAL - 1
	full_bank.record_result(false, 60.0)
	check(full_bank.materials == Loot.MATERIAL_LIMIT and full_bank.drought_materials == 0 and full_bank.reward_summary == "LOSS | NO DROP", "uncredited relief at full bank is not advertised as earnings")
	var dry_drop := Loot.new(8002)
	dry_drop.quiet = true
	dry_drop.live_matches = 10
	dry_drop.live_wins = 4
	dry_drop.dry_wins = Loot.LIVE_DROP_DROUGHT - 1
	dry_drop.record_result(true, 60.0)
	check(dry_drop.equipped + dry_drop.discarded >= 1, "fifth dry live win yields a drop or salvage")
	var dry_offline := Loot.new(8003)
	dry_offline.quiet = true
	dry_offline.offline_dry_wins = Loot.OFFLINE_DROP_DROUGHT - 1
	# Strong gear still loses sometimes, but this long seeded claim has ample wins.
	dry_offline.gear.fill(5.0)
	var dry_claim := dry_offline.offline(86400)
	check(Value.integer(dry_claim["wins"], -1) > 0 and Value.integer(dry_claim["drops"], -1) >= 1 and Value.integer(dry_claim["drops"], -1) == Value.integer(dry_claim["upgrades"], -1) + Value.integer(dry_claim["discarded"], -1), "offline drought yields accounted loot across claims")
	check(dry_offline.live_matches == 0 and dry_offline.live_wins == 0, "offline guarantee never records live wins")
	var visible_drop := Loot.new(8004)
	check(visible_drop.offer(0, 2.0) and visible_drop.notification_serial == 1, "common upgrade has a notice")
	# Force the independent next notice outside the priority window.
	visible_drop.notification_tick = -10000
	check(not visible_drop.offer(0, 0.0) and visible_drop.notification_serial == 2 and visible_drop.history[0].begins_with("SALVAGED"), "common salvage has a notice and history")
	var offline_notice := Loot.new(9910)
	offline_notice.notify("LIVE TEST", 6)
	var prior_notice_serial := offline_notice.notification_serial
	offline_notice.add_materials(600)
	var offline_notice_report := offline_notice.offline(86400 * 30)
	check(Value.integer(offline_notice_report.get("wins", 0), 0) > 0 and Value.integer(offline_notice_report.get("drops", 0), 0) > 0, "offline notice fixture earns rewards")
	check(offline_notice.notification_serial == prior_notice_serial and offline_notice.notification_text == "LIVE TEST", "offline rewards preserve existing live notice")
	check(not offline_notice.suppress_live_notice and not offline_notice.history.is_empty(), "offline notice suppression restores state and retains history")
	offline_notice.notify("NEW LIVE TEST", 6)
	check(offline_notice.notification_serial == prior_notice_serial + 1, "live notices resume after offline processing")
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
	check(craft_only.spending_samples == 0, "automation alone does not double-count spending")
	var live_spend := Loot.new(9501)
	live_spend.quiet = true
	live_spend.add_materials(12)
	live_spend.record_result(false, 60.0)
	check(live_spend.auto_crafted == 1 and live_spend.spending_samples == 1 and live_spend.spend_ema > 0.0, "live automation records aggregate spending once")
	var build := Loot.new(31)
	check(build.offer(0, 1.0, 0, 3, 1, 0), "first set piece")
	check(build.offer(1, 1.0, 2, 3, 4, 0), "second set piece")
	check(not build.offer(1, 1.001, 2, 3, 4, -1), "full build protects active set threshold")
	var promote := Loot.new(32)
	promote.offer(0, 1.0, 0, 2, 33, 0)
	promote.add_materials(promote.fusion_cost(0))
	check(promote.fuse(0) and promote.gear_rarity[0] == 3 and promote.gear_set[0] == 0 and (promote.gear_bonus[0] & 33) == 33, "fusion retains set and affixes")
	# Fusion never spends a promotion on an entirely redundant roll when an
	# eligible affix is missing. Existing bits and rarity floors are retained.
	var fusion_bonus := Loot.new(9032)
	fusion_bonus.quiet = true
	for draw in 40:
		var mask := fusion_bonus.fusion_mask(63, 3)
		check(mask == 127, "redundant fusion rolls unlock the last eligible base affix")
		check(fusion_bonus.fusion_mask(127, 3) == 127, "full base pool cannot gain an ineligible signature")
		var legendary_mask := fusion_bonus.fusion_mask(127, 4)
		check((legendary_mask & 127) == 127 and (legendary_mask & ~127) != 0, "legendary promotion preserves base affixes and adds signature")
	var fusion_preview := Loot.new(9901)
	fusion_preview.quiet = true
	fusion_preview.gear_rarity[0] = 3
	fusion_preview.gear_bonus[0] = 127
	fusion_preview.add_materials(200)
	var fusion_base := Loot.profile(fusion_preview.gear, fusion_preview.gear_affix, fusion_preview.gear_bonus, fusion_preview.gear_set)
	var promotion_power := Loot.log10(Loot.RARITY_FACTORS[4] / Loot.RARITY_FACTORS[3])
	var power_only := fusion_preview.item_score(0, promotion_power, fusion_preview.gear_affix[0], 4, 127, -1, fusion_base)
	var fusion_rng := fusion_preview.rng.state
	check(fusion_preview.fusion_preview_gain(0, promotion_power, 4, fusion_base) > power_only, "fusion preview values new signature eligibility")
	fusion_preview.gear_bonus[0] = 0
	var signature_base := Loot.profile(fusion_preview.gear, fusion_preview.gear_affix, fusion_preview.gear_bonus, fusion_preview.gear_set)
	var signature_sum := 0.0
	for bit in range(Loot.BASE_AFFIX_COUNT, Loot.BONUS_NAMES.size()):
		signature_sum += fusion_preview.item_score(0, promotion_power, fusion_preview.gear_affix[0], 4, 1 << bit, -1, signature_base)
	check(is_equal_approx(fusion_preview.fusion_preview_gain(0, promotion_power, 4, signature_base), signature_sum / float(Loot.BONUS_NAMES.size() - Loot.BASE_AFFIX_COUNT)), "legendary preview accounts for guaranteed new signature even when base affixes are missing")
	fusion_preview.gear_bonus[0] = 127
	check(fusion_preview.best_fusion_slot() >= 0 and fusion_preview.rng.state == fusion_rng and fusion_preview.materials == 200 and fusion_preview.gear_bonus[0] == 127, "fusion selection is non-mutating and RNG-free")
	fusion_preview.save_error = true
	check(fusion_preview.best_fusion_slot() == -1, "failed save disables fusion selection")
	var craft_guard := Loot.new(9033)
	craft_guard.quiet = true
	craft_guard.add_materials(100)
	check(craft_guard.can_craft(0) and not craft_guard.can_craft(-1) and not craft_guard.can_craft(Loot.SLOTS.size()), "craft eligibility checks slot boundaries")
	craft_guard.gear[0] = 1.0e20
	check(not craft_guard.craft_can_improve(0) and not craft_guard.can_craft(0) and not craft_guard.craft(0) and craft_guard.materials == 100, "unrepresentable craft is disabled and never charges")
	craft_guard.save_error = true
	var saved_priority := craft_guard.priority
	craft_guard.cycle_priority()
	check(craft_guard.priority == saved_priority and not craft_guard.can_craft(1), "save errors block priority changes and manual crafting")
	var capped_divine := Loot.new(9920)
	capped_divine.quiet = true
	capped_divine.gear.fill(1.0e20)
	capped_divine.gear_rarity.fill(6)
	capped_divine.gear_bonus.fill(2047)
	# Leave only a useful chance affix missing; the power increment is
	# too small to represent, but chance is still an independent stat.
	capped_divine.gear_bonus[0] = 2047 & ~(1 << 5)
	capped_divine.add_materials(100)
	var capped_before := capped_divine.gear[0]
	var capped_cost := capped_divine.craft_cost(0)
	check(capped_divine.craft_power(0) == capped_before and capped_divine.craft_affix_preview(0) == "CHANCE", "Divine affix-only preview at precision limit")
	check(capped_divine.best_craft_slot() == 0 and capped_divine.craft_efficiency(0) > 0.0, "automation can choose useful affix-only craft")
	# Seed the milestone to isolate the craft history from a milestone notice.
	capped_divine.power_milestone = floorf(Loot.mean_power(capped_divine.gear))
	check(capped_divine.craft(0) and capped_divine.gear[0] == capped_before and capped_divine.gear_bonus[0] == 2047 and capped_divine.materials == 100 - capped_cost, "affix-only craft adds advertised bit and charges once")
	check(capped_divine.history[0] == "DIVINE AFFIX HEAD +CHANCE", "affix-only history identifies the actual awarded stat")
	check(not capped_divine.can_craft(0) and not capped_divine.craft(0) and capped_divine.materials == 100 - capped_cost, "fully unlocked precision-limited item cannot charge again")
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
	var tie_pity := Loot.new(9043)
	tie_pity.quiet = true
	tie_pity.gear.fill(1.0)
	tie_pity.gear_rarity.fill(3)
	tie_pity.gear_rarity[4] = 2
	tie_pity.gear_rarity[5] = 2
	tie_pity.gear_bonus[4] = 1
	check(tie_pity.weakest_slot() == 5 and tie_pity.slot_is_weaker(5, 4), "equal-power catchup favors lower tier and fewer affixes")
	check(tie_pity.roll_drop(1.0, 2, true) and tie_pity.gear[5] > 1.0 and tie_pity.gear[0] == 1.0, "pity targets the weaker tied slot")
	tie_pity.gear[0] = 0.5
	check(tie_pity.weakest_slot() == 0, "actual power takes priority over rarity ties")
	# A retained Mythic tier must roll Mythic metadata, even when the
	# random rarity is only Rare. Previously these items got no signatures.
	for seed_index in 12:
		var retained_pity := Loot.new(9400 + seed_index)
		retained_pity.quiet = true
		retained_pity.gear.fill(2.0)
		retained_pity.gear[0] = 1.0
		retained_pity.gear_rarity[0] = 5
		retained_pity.gear_bonus[0] = 1
		check(retained_pity.roll_drop(1.0, 2, true, false), "high-tier pity equips")
		check(retained_pity.gear_rarity[0] >= 5 and (retained_pity.gear_bonus[0] & 1) != 0 and Loot._bit_count(retained_pity.gear_bonus[0] & ~127) == 2, "retained Mythic pity rolls two signature affixes")
	var before_pity := pity.gear[0]
	check(pity.roll_drop(0.0, 2, true) and pity.gear[0] > before_pity and (pity.gear_bonus[0] & 127) == 127 and Loot._bit_count(pity.gear_bonus[0] & ~127) == 2 and pity.gear_rarity[0] == 6 and pity.gear_set[0] == 0, "pity preserves max-tier metadata and adds natural signatures")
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
	fixture.add_materials(600)
	fixture.pending = {"wins": 10, "drops": 1, "upgrades": 1, "discarded": 0, "after": 2.0}
	# JSON decodes numeric fields as floats; compare the serialized representation,
	# not the original in-memory Dictionary with integer Variants.
	var expected_pending: Variant = JSON.parse_string(JSON.stringify(fixture.pending, "", true, true))
	check(expected_pending is Dictionary, "parse expected transaction report")
	var temp := FileAccess.open(test_path + ".tmp", FileAccess.WRITE)
	if temp != null:
		check(temp.store_string(JSON.stringify(fixture._snapshot(), "", true, true)), "write interrupted synthetic save")
		temp.close()
	else:
		check(false, "open interrupted save fixture")
	var recovered := Loot.new(47, test_dir)
	check(not recovered.save_error, "recover complete newer transaction without save error")
	check(recovered.gear[0] == 2.0, "recover newer transaction equipment")
	check(recovered.materials == 600 and recovered.crafted == 0 and recovered.fused == 0, "clock rollback load never spends banked materials")
	if expected_pending is Dictionary:
		var expected_report: Dictionary = expected_pending
		check(recovered.pending == expected_report, "recover complete newer transaction report")
	else:
		check(false, "recover complete newer transaction report: invalid expected fixture")
	check(Value.integer(recovered.pending.get("wins"), -1) == 10 and Value.integer(recovered.pending.get("drops"), -1) == 1 and Value.integer(recovered.pending.get("upgrades"), -1) == 1 and Value.integer(recovered.pending.get("discarded"), -1) == 0 and Value.number(recovered.pending.get("after"), NAN) == 2.0, "recovered reward values unchanged")
	check(not FileAccess.file_exists(test_path + ".tmp"), "temporary transaction finalized")
	var reopened := Loot.new(48, test_dir)
	check(not reopened.save_error and reopened.pending == recovered.pending and reopened.gear == recovered.gear and reopened.materials == 600, "reopen does not duplicate rewards or spend materials")
	# Remove only these explicitly named synthetic loot fixtures.
	for extension: String in [".tmp", ".pre-rpg.bak", ".pre-auto.bak", ".pre-reforge.bak"]:
		if FileAccess.file_exists(test_path + extension):
			DirAccess.remove_absolute(test_path + extension)
	DirAccess.remove_absolute(test_path)
	DirAccess.remove_absolute(test_dir)
	# Long-session stress with synthetic match outcomes, no neural agents.
	var stress := Loot.new(9157)
	stress.quiet = true
	var start_ms := Time.get_ticks_msec()
	var random := RandomNumberGenerator.new()
	random.seed = 44
	for match_index in 5000:
		stress.new_enemy()
		stress.record_result(random.randf() < 0.58)
		if match_index % 250 == 0:
			stress.add_materials(240)
			var claim := stress.offline(86400 * 7)
			check(Value.integer(claim["drops"], -1) == Value.integer(claim["upgrades"], -1) + Value.integer(claim["discarded"], -1), "stress reward totals")
		check(stress.materials >= 0 and stress.materials <= Loot.MATERIAL_LIMIT and stress.history.size() <= Loot.HISTORY_LIMIT, "bounded stress state")
	check(stress.live_matches == 5000 and stress.live_wins <= stress.live_matches and stress.boss_matches > 0, "long-session match counters")
	for power in stress.gear:
		check(is_finite(power) and power >= 0.0, "finite long-session gear")
	var stress_copy := Loot.new(9158)
	check(stress_copy._restore(stress._snapshot()) and stress_copy._snapshot() == stress._snapshot(), "long-session roundtrip")
	print("NEAT loot stress: 5000 synthetic matches in %d ms" % (Time.get_ticks_msec() - start_ms))
	var adaptive := Loot.new(50)
	adaptive.quiet = true
	adaptive.boss = true
	for i in 20:
		adaptive.record_result(false)
	check(adaptive.boss_matches == 20 and adaptive.boss_scale() < 1.0, "boss losses ease scaling")
	for i in 40:
		adaptive.record_result(true)
	check(adaptive.boss_scale() > 1.0 and adaptive.strategy_index() == 1, "boss wins and strategy rotation")
	var rate_before := adaptive.boss_win_rate
	adaptive.offline(86400)
	check(adaptive.boss_win_rate == rate_before and adaptive.boss_matches == 60, "offline does not train boss rate")
	check(Loot.regen_fraction(10000.0) <= Loot.REGEN_PER_FRAME and Loot.regen_fraction(-1.0) == 0.0, "regen cap")
	check(Combat.loot_heal(100000, 100000, 10.0) == 12000 and Combat.loot_heal(100, 100000, 10.0) == 100, "lifesteal caps")
	var divine := Loot.new(51)
	divine.quiet = true
	divine.gear_rarity[0] = 6
	divine.gear_set[0] = 0
	divine.gear_bonus[0] = 32
	divine.add_materials(divine.craft_cost(0))
	check(divine.craft(0) and is_equal_approx(divine.gear[0], Loot.log10(1.25)) and divine.gear_set[0] == 0 and divine.gear_bonus[0] == 33, "divine craft preserves and extends affixes")
	check(divine.history[0] == "DIVINE CRAFT HEAD +HP", "normal Divine craft history names the added affix")
	divine.gear[1] = 10.0
	check(divine.slot_weight(0, Loot.mean_power(divine.gear)) > divine.slot_weight(1, Loot.mean_power(divine.gear)), "lagging slot preference")
	var carry := Loot.new(52)
	carry.quiet = true
	carry.match_seconds = 120.0
	var idle_report := Loot.new(9041)
	idle_report.quiet = true
	idle_report.merge_report(idle_report.offline(240))
	check(idle_report.pending.is_empty() and is_equal_approx(idle_report.offline_win_carry, 0.5), "short restart saves partial progress without empty popup")
	var idle_copy := Loot.new(9042)
	check(idle_copy._restore(idle_report._snapshot()) and is_equal_approx(idle_copy.offline_win_carry, 0.5), "silent offline progress survives save roundtrip")
	idle_copy.merge_report({"seconds": 480, "wins": 0, "losses": 1})
	check(not idle_copy.pending.is_empty(), "loss-only offline results remain visible")
	idle_copy.merge_report({"seconds": 15, "wins": 0, "losses": 0, "penalty_remaining": 285})
	check(Value.integer(idle_copy.pending["seconds"], 0) == 495 and Value.integer(idle_copy.pending["losses"], 0) == 1 and Value.integer(idle_copy.pending["penalty_remaining"], 0) == 285, "short claim updates existing unacknowledged report")
	var report_merge := Loot.new(9401)
	report_merge.quiet = true
	report_merge.merge_report({"wins": 2, "losses": 1, "materials_earned": 5, "materials_spent": 1, "slot": 0, "best": 2.0, "best_tier": 2})
	report_merge.merge_report({"wins": 1, "losses": 0, "slot": 1, "best": 2.0, "best_tier": 4, "offline_sim_partial": true})
	check(Value.flag(report_merge.pending.get("materials_partial", false)) and Value.flag(report_merge.pending.get("offline_sim_partial", false)), "incomplete incoming reports cannot invent full totals")
	check(Value.integer(report_merge.pending["slot"], -1) == 1 and Value.integer(report_merge.pending["best_tier"], -1) == 4, "equal-power report prefers rarer drop")
	report_merge.merge_report({"wins": 1, "losses": 0, "materials_earned": 1, "materials_spent": 0, "slot": 2, "best": 1.9, "best_tier": 6})
	check(Value.integer(report_merge.pending["slot"], -1) == 1 and Value.flag(report_merge.pending.get("materials_partial", false)) and Value.flag(report_merge.pending.get("offline_sim_partial", false)), "stronger power wins and partial flags stay sticky")
	report_merge.merge_report({"wins": 2, "losses": 1, "elite_wins": 1, "elite_losses": 0, "world_wins": 0, "world_losses": 1})
	check(Loot.has_boss_breakdown(report_merge.pending) and Value.flag(report_merge.pending.get("boss_breakdown_partial", false)) and Value.integer(report_merge.pending["elite_wins"], -1) == 1, "legacy report keeps known boss counts marked partial")
	report_merge.merge_report({"wins": 0, "losses": 1, "penalty_seconds": 300, "penalty_paid": 0, "penalty_remaining": 300})
	check(Value.flag(report_merge.pending.get("penalty_partial", false)) and Value.integer(report_merge.pending["penalty_seconds"], -1) == 300, "legacy report labels known penalty without inventing missing totals")
	var report_copy := Loot.new(9402)
	check(report_copy._restore(report_merge._snapshot()) and report_copy.pending == report_merge.pending, "merged report metadata survives restore")
	var full_penalty := Loot.new(9950)
	full_penalty.merge_report({"losses": 1, "penalty_seconds": 300})
	full_penalty.merge_report({"losses": 1, "penalty_seconds": 300})
	check(not Value.flag(full_penalty.pending.get("penalty_partial", false)) and Value.integer(full_penalty.pending["penalty_seconds"], -1) == 600, "complete penalty reports remain complete")
	var stage_edges := PackedFloat64Array([0.0, 2.0, 0.0, 3.0, 0.0])
	check(Loot.offline_stage_for_draw(stage_edges, 0.0) == 1 and Loot.offline_stage_for_draw(stage_edges, 2.0) == 3 and Loot.offline_stage_for_draw(stage_edges, 5.0) == 3, "weighted difficulty boundaries never select zero-weight bands")
	check(Loot.offline_stage_for_draw(stage_edges, 1.999) == 1 and Loot.offline_stage_for_draw(stage_edges, 4.999) == 3, "weighted difficulty intervals retain their probabilities")
	var first := carry.offline_schedule(240, 1.0, 480)
	var second := carry.offline_schedule(240, 1.0, 480)
	check(Value.integer(first["wins"], -1) == 0 and Value.integer(second["wins"], -1) == 1 and is_zero_approx(carry.offline_win_carry), "fractional offline fight time carries")
	var locked := Loot.new(9801)
	locked.quiet = true
	locked.offline_schedule(240, 1.0, 480)
	locked.match_seconds = 240.0
	var locked_copy := Loot.new(9802)
	check(locked_copy._restore(locked._snapshot()) and locked_copy.offline_carry_duration == 480 and locked_copy.offline_fight_remaining() == 240, "partial fight duration survives changed live speed and restore")
	var almost := locked_copy.offline_schedule(239, 1.0, 960)
	check(Value.integer(almost["wins"], -1) == 0 and locked_copy.offline_fight_remaining() == 1, "slower new fights cannot erase elapsed seconds")
	var finished := locked_copy.offline_schedule(961, 1.0, 960)
	check(Value.integer(finished["wins"], -1) == 2 and locked_copy.offline_carry_duration == 0, "new fight duration applies after the unfinished fight")
	var faster := Loot.new(9803)
	faster.offline_schedule(700, 1.0, 960)
	var faster_loss := faster.offline_schedule(260, 0.0, 480)
	check(Value.integer(faster_loss["losses"], -1) == 1 and faster.offline_penalty_remaining == 300 and faster.offline_carry_duration == 0, "faster new fights preserve old duration and loss cooldown")
	var legacy_duration := locked._snapshot()
	(legacy_duration["automation"] as Dictionary).erase("offline_carry_duration")
	check(locked_copy._restore(legacy_duration) and locked_copy.offline_carry_duration == 960 and locked_copy.offline_fight_remaining() == 480, "legacy carry uses saved fight estimate")
	var bad_duration := locked._snapshot()
	bad_duration["automation"]["offline_carry_duration"] = 479
	var stable_duration := locked_copy._snapshot()
	check(not locked_copy._restore(bad_duration) and locked_copy._snapshot() == stable_duration, "invalid locked fight duration rejected transactionally")
	var penalty := Loot.new(8200)
	penalty.quiet = true
	var lost := penalty.offline_schedule(480, 0.0, 480)
	check(Value.integer(lost["losses"], -1) == 1 and Value.integer(lost["wins"], -1) == 0 and penalty.offline_penalty_remaining == 300, "each defeat starts exactly five minutes of penalty")
	var penalty_copy := Loot.new(8201)
	check(penalty_copy._restore(penalty._snapshot()) and penalty_copy.offline_penalty_remaining == 300, "penalty persists across restart")
	var penalty_only := penalty_copy.offline(299)
	check(Value.integer(penalty_only["wins"], -1) == 0 and Value.integer(penalty_only["drops"], -1) == 0 and penalty_copy.offline_penalty_remaining == 1, "cooldown time cannot produce loot")
	var after_penalty := penalty_copy.offline_schedule(481, 1.0, 480)
	check(Value.integer(after_penalty["wins"], -1) == 1 and Value.integer(after_penalty["penalty_paid"], -1) == 1 and penalty_copy.offline_penalty_remaining == 0, "remaining penalty paid before next fight")
	var bad_penalty := penalty._snapshot()
	bad_penalty["automation"]["offline_penalty_remaining"] = 301
	check(not penalty._restore(bad_penalty) and penalty.offline_penalty_remaining == 300, "invalid cooldown rejected transactionally")
	var weak := Loot.new(8202)
	var strong := Loot.new(8202)
	strong.gear.fill(5.0)
	strong.gear_bonus.fill(127)
	check(strong.offline_win_probability() > weak.offline_win_probability() and strong.offline_win_probability() <= 0.85 and weak.offline_win_probability() >= 0.15, "equipped stats improve offline odds without eliminating losses")
	var budget_test_offline := Loot.new(8203)
	var duration := 86400 * 30
	var simulated := budget_test_offline.offline_schedule(duration, 0.5, 480)
	var sim_wins := Value.integer(simulated["wins"], 0)
	var sim_losses := Value.integer(simulated["losses"], 0)
	var sim_paid := Value.integer(simulated["penalty_paid"], 0)
	check(sim_wins > 0 and sim_losses > 0 and sim_paid + budget_test_offline.offline_penalty_remaining == sim_losses * 300, "batched losses charge exactly five minutes each")
	check((sim_wins + sim_losses) * 480 + sim_paid + roundi(budget_test_offline.offline_win_carry * 480.0) == duration, "batched simulation conserves elapsed time")
	var bulk := Loot.new(53)
	bulk.quiet = true
	for slot in Loot.SLOTS.size():
		bulk.gear[slot] = 100.0
		bulk.gear_bonus[slot] = 127
		bulk.gear_set[slot] = 0
		bulk.gear_rarity[slot] = 6
	var discarded_before := bulk.discarded
	var bulk_report := bulk.offline(86400 * 365 * 100)
	check(bulk.discarded - discarded_before == Value.integer(bulk_report["discarded"], -1), "offline rejected group accounting")
	var bad_carry := carry._snapshot()
	bad_carry["automation"]["offline_win_carry"] = 1.0
	check(not carry._restore(bad_carry), "invalid fractional carry rejected")
	# Regression audit: new state defaults and validation, no real checkpoint access.
	var economy := Loot.new(81)
	economy.quiet = true
	check(economy.craft_cost(0) == 12, "economy starts neutral")
	for i in 100:
		economy.update_economy(0)
	check(economy.economy_factor() >= 0.75 and economy.craft_cost(0) < 12, "low income discount")
	var discount := economy.economy_factor()
	for i in 100:
		economy.update_economy(20)
	check(economy.economy_factor() >= discount and economy.economy_factor() <= 1.0, "no adaptive surcharge")
	economy.encounter_scale = 0.82
	var easy_reward := economy.boss_reward_materials()
	economy.encounter_scale = 1.18
	check(economy.boss_reward_materials() > easy_reward and is_equal_approx(economy.boss_reward_factor(), 1.18), "harder boss rewards")
	check(is_equal_approx(Combat.loot_ratio(10000.0, 0.0, 10000.0), 20000.0), "no arbitrary positive critical damage ceiling")
	check(is_equal_approx(Combat.loot_ratio(0.0, 10000.0), -2.0), "damage ratio floor")
	check(Combat.loot_hit_cap(1000000.0, 100000) == 65000.0, "single hit resolution cap")
	check(Combat.loot_hit_cap(123.0, 100000) == 123.0, "ordinary damage unaffected by cap")
	check(Arcade.watchdog_next(100, false, true) == 100, "watchdog ignores pause")
	check(Arcade.watchdog_next(100, true, false) == 0, "watchdog resets on completed match")
	check(Arcade.watchdog_next(Arcade.WATCHDOG_STOP_STEPS - 1, false, false) == Arcade.WATCHDOG_STOP_STEPS, "watchdog reaches stop threshold")
	var milestone := Loot.new(82)
	milestone.quiet = true
	milestone.gear.fill(2.1)
	milestone.check_milestone()
	var history_count := milestone.history.size()
	milestone.check_milestone()
	check(milestone.power_milestone == 2.0 and milestone.history.size() == history_count, "milestones awarded once")
	var audit_copy := Loot.new(83)
	check(audit_copy._restore(milestone._snapshot()) and audit_copy.power_milestone == 2.0, "milestone save roundtrip")
	var audit_bad := economy._snapshot()
	audit_bad["automation"]["income_ema"] = -1.0
	var before_audit := audit_copy._snapshot()
	check(not audit_copy._restore(audit_bad) and audit_copy._snapshot() == before_audit, "invalid economy state rejected transactionally")
	var audit_legacy := milestone._snapshot()
	for key: String in ["income_ema", "economy_samples", "power_milestone", "offline_materials_earned"]:
		(audit_legacy["automation"] as Dictionary).erase(key)
	check(audit_copy._restore(audit_legacy) and audit_copy.gear == milestone.gear and audit_copy.power_milestone == 2.0, "older save keeps gear without replaying milestone")
	var offline_audit := Loot.new(84)
	offline_audit.quiet = true
	var offline_result := offline_audit.offline(86400 * 365)
	check(Value.integer(offline_result["materials_earned"], -1) - Value.integer(offline_result["materials_spent"], -1) == Value.integer(offline_result["materials"], -2), "gross offline materials reconcile")
	check(offline_audit.economy_samples == 0, "offline does not train live economy")
	offline_audit.merge_report(offline_result)
	var total_before := Value.integer(offline_audit.pending["materials_earned"], 0)
	offline_audit.merge_report(offline_result)
	check(Value.integer(offline_audit.pending["materials_earned"], -1) == total_before * 2, "merged offline gross reporting")
	# Reforge/pity and compatibility audit, in memory only.
	var reforge_test := Loot.new(101)
	reforge_test.quiet = true
	reforge_test.gear[0] = 2.0
	reforge_test.gear_affix[0] = 0
	reforge_test.gear_rarity[0] = 2
	reforge_test.gear_set[0] = 0
	reforge_test.gear_bonus[0] = 1
	reforge_test.add_materials(100)
	var before_reforge := reforge_test.materials
	var reforge_price := reforge_test.reforge_cost(0)
	var bit := reforge_test.reforge_bit(0)
	check(bit >= 0 and reforge_test.reforge(0, bit), "useful additive reforge")
	check(reforge_test.gear[0] == 2.0 and reforge_test.gear_affix[0] == 0 and reforge_test.gear_rarity[0] == 2 and reforge_test.gear_set[0] == 0 and (reforge_test.gear_bonus[0] & 1) == 1, "reforge retains all original gear metadata")
	check(reforge_test.materials == before_reforge - reforge_price and reforge_test.reforged == 1, "reforge exact cost and count")
	check(not reforge_test.reforge(0, bit), "duplicate affix cannot charge materials")
	check(reforge_test.spending_samples == 1 and reforge_test.spend_ema > 0.0, "only successful manual reforge records spending")
	# Natural Rare–Mythic drops each have room for one useful reforge.
	for tier in range(2, 6):
		var natural := Loot.new(9100 + tier)
		natural.quiet = true
		natural.gear_rarity[0] = tier
		natural.gear_bonus[0] = natural.roll_bonus(tier)
		natural.add_materials(100)
		var original_mask := natural.gear_bonus[0]
		var natural_cost := natural.reforge_cost(0)
		var natural_bit := natural.reforge_bit(0)
		check(natural_cost < Loot.MATERIAL_LIMIT and natural_bit >= 0, "naturally rolled gear can reforge")
		check(natural.reforge(0, natural_bit) and (natural.gear_bonus[0] & original_mask) == original_mask, "reforge preserves naturally rolled affixes")
		check(natural.reforge_cost(0) == Loot.MATERIAL_LIMIT and natural.materials == 100 - natural_cost, "reforge cap and exact cost after extra affix")
	# A minor downgrade must not erase a valuable tier, but a substantial gain may.
	var retention := Loot.new(9106)
	retention.quiet = true
	retention.gear[0] = 1.0
	retention.gear_rarity[0] = 5
	check(retention.item_score(0, 1.0, retention.gear_affix[0], 0, 0, -1) < 0.0, "rarity downgrade has a bounded penalty")
	check(retention.item_score(0, 1.0, retention.gear_affix[0], 6, 0, -1) == 0.0, "rarity alone does not equip")
	check(not retention.offer(0, 1.01, retention.gear_affix[0], 0), "minor common drop cannot erase mythic tier")
	check(retention.offer(0, 2.0, retention.gear_affix[0], 0), "large combat improvement can still replace higher tier")
	var reforge_auto := Loot.new(102)
	reforge_auto.quiet = true
	reforge_auto.gear_rarity.fill(2)
	reforge_auto.gear.fill(1.0e20)
	reforge_auto.gear_bonus.fill(1)
	reforge_auto.add_materials(25)
	reforge_auto.automate()
	check(reforge_auto.reforged == 1 and reforge_auto.materials == 1, "automatic reforge bounded to one and pays once")
	var pity_adaptive := Loot.new(103)
	pity_adaptive.quiet = true
	check(pity_adaptive.pity_target() == Loot.PITY_WINS, "neutral pity target")
	pity_adaptive.recent_win_rate = 0.0
	pity_adaptive.dry_matches = 40
	check(pity_adaptive.pity_target() == Loot.MIN_PITY_WINS and pity_adaptive.offline_pity_target() == 150, "losing drought receives earlier pity")
	pity_adaptive.offline_dry_wins = 149
	check(not pity_adaptive.offline_pity_due() and pity_adaptive.offline_pity_text() == "149/150", "offline pity progress below threshold")
	pity_adaptive.offline_dry_wins = 151
	check(pity_adaptive.offline_pity_due() and pity_adaptive.offline_pity_text() == "150/150 READY", "offline pity readiness clamps display only")
	var earned_pity := Loot.new(9960)
	earned_pity.quiet = true
	earned_pity.recent_win_rate = 0.0
	earned_pity.offline_dry_wins = 150
	earned_pity.record_result(true, 60.0)
	check(earned_pity.offline_pity_target() > 150 and earned_pity.offline_pity_due() and earned_pity.offline_pity_text() == "150/150 READY", "live victory cannot revoke earned offline pity")
	var earned_copy := Loot.new(9961)
	check(earned_copy._restore(earned_pity._snapshot()) and earned_copy.offline_pity_due(), "earned offline pity survives restore")
	var invalid_latch := earned_pity._snapshot()
	invalid_latch["automation"]["offline_pity_latched"] = "true"
	check(not earned_copy._restore(invalid_latch) and earned_copy.offline_pity_due(), "invalid pity latch rejected transactionally")
	earned_copy.quiet = true
	earned_copy.gear.fill(100.0)
	var earned_report := earned_copy.offline(86400 * 2)
	check(Value.integer(earned_report["wins"], 0) > 0 and Value.integer(earned_report["upgrades"], 0) > 0 and not earned_copy.offline_pity_latched and earned_copy.offline_dry_wins == 0, "offline equipment upgrade clears earned readiness")
	pity_adaptive.dry_matches = Loot.PITY_MATCH_LIMIT / 2
	check(is_equal_approx(pity_adaptive.pity_progress(), 0.5), "pity progress includes completed matches without wins")
	pity_adaptive.dry_matches = Loot.PITY_MATCH_LIMIT
	check(pity_adaptive.pity_due() and pity_adaptive.pity_progress() == 1.0, "match drought pity due on next victory")
	var pity_routes := Loot.new(9931)
	pity_routes.dry_wins = pity_routes.pity_target()
	check(pity_routes.pity_wins_due() and not pity_routes.pity_matches_due() and pity_routes.pity_due(), "win-only pity route independently ready")
	pity_routes.dry_wins = 0
	pity_routes.dry_matches = Loot.PITY_MATCH_LIMIT
	check(not pity_routes.pity_wins_due() and pity_routes.pity_matches_due() and pity_routes.pity_due(), "match-only pity route independently ready")
	pity_adaptive.record_result(false)
	check(pity_adaptive.live_pity_rewards == 0 and pity_adaptive.live_wins == 0, "loss does not award pity")
	var parity := Loot.new(104)
	parity.gear[7] = 10.0
	check(parity.catchup_chance(Loot.mean_power(parity.gear)) > 0.25 and parity.slot_weight(0, Loot.mean_power(parity.gear)) > parity.slot_weight(7, Loot.mean_power(parity.gear)), "dominant slot does not dominate future allocation")
	check(parity.binomial(100, 1.0) == 100 and parity.binomial(100, 0.0) == 0, "binomial endpoints")
	var symmetric := Loot.new(105)
	var complement := Loot.new(105)
	check(symmetric.binomial(100000, 0.99) + complement.binomial(100000, 1.0 - 0.99) == 100000, "binomial complement for rare failures")
	var sparse := Loot.new(9940)
	var sparse_sum := 0.0
	var sparse_square_sum := 0.0
	for trial in 4000:
		var successes := sparse.binomial(1200, 0.02)
		check(successes >= 0 and successes <= 1200, "sparse binomial stays inside trial count")
		sparse_sum += float(successes)
		sparse_square_sum += float(successes * successes)
	var sparse_mean := sparse_sum / 4000.0
	var sparse_variance := sparse_square_sum / 4000.0 - sparse_mean * sparse_mean
	check(absf(sparse_mean - 24.0) < 0.6 and absf(sparse_variance - 23.52) < 2.5, "sparse binomial mean and variance match configured probability")
	var sparse_high := Loot.new(9941)
	var sparse_low := Loot.new(9941)
	check(sparse_high.binomial(100000, 0.9999) + sparse_low.binomial(100000, 1.0 - 0.9999) == 100000, "rare failure complement uses sparse sampler")
	check(sparse.binomial(100000, 1.0e-20) == 0, "tiny probability avoids overflowing gap conversion")
	check(Arcade.watchdog_dwell_next(12, false, true) == 12 and Arcade.watchdog_dwell_next(12, true, false) == 0 and Arcade.watchdog_dwell_next(12, false, false) == 13, "watchdog phase dwell tracks transitions and pause")
	var reforge_copy := Loot.new(106)
	check(reforge_copy._restore(reforge_test._snapshot()) and reforge_copy._snapshot() == reforge_test._snapshot(), "reforge counters and gear roundtrip")
	var legacy_reforge := reforge_test._snapshot()
	for key: String in ["reforged", "dry_matches", "live_pity_rewards"]:
		(legacy_reforge["automation"] as Dictionary).erase(key)
	check(reforge_copy._restore(legacy_reforge) and reforge_copy.gear == reforge_test.gear and reforge_copy.gear_bonus == reforge_test.gear_bonus and reforge_copy.reforged == 0, "pre-reforge save metadata retained")
	var corrupt_reforge := reforge_test._snapshot()
	corrupt_reforge["automation"]["reforged"] = -1
	var stable_reforge := reforge_copy._snapshot()
	check(not reforge_copy._restore(corrupt_reforge) and reforge_copy._snapshot() == stable_reforge, "invalid reforge counter rejected transactionally")
	var reforge_offline := reforge_auto.offline(86400 * 365)
	check(Value.integer(reforge_offline["reforges"], -1) >= 0 and Value.integer(reforge_offline["drops"], -1) == Value.integer(reforge_offline["upgrades"], -1) + Value.integer(reforge_offline["discarded"], -1), "offline weighted allocation and reforge accounting")
	# Budget, set completion, relief, compatibility and zero-duration regression.
	var budget_test := Loot.new(110)
	budget_test.quiet = true
	budget_test.auto_crafted = 500
	budget_test.crafted = 500
	budget_test.add_materials(12)
	budget_test.automate()
	check(budget_test.auto_crafted == 501 and budget_test.budget_spends == 1 and budget_test.materials == 0, "historical crafts do not strand current budget")
	budget_test.budget_spends = 2
	budget_test.add_materials(12)
	budget_test.automate()
	check(budget_test.materials == 12, "two-spend reserve")
	budget_test.add_materials(24)
	budget_test.automate()
	check(budget_test.fused == 1 and budget_test.budget_spends == 0, "fusion releases reserve")
	var set_test := Loot.new(111)
	set_test.quiet = true
	set_test.gear_set[0] = 1
	check(set_test.preferred_set(1) == 1 and set_test.preferred_set(0) == -1, "set goal excludes replaced piece")
	var set_threshold := Loot.new(9930)
	set_threshold.gear_set = PackedInt32Array([0, 0, 0, 0, 0, 0, 1, -1])
	check(set_threshold.preferred_set(7) == 1, "one-piece threshold beats a larger set two pieces away")
	set_threshold.gear_set = PackedInt32Array([0, 0, 0, 1, -1, -1, -1, -1])
	check(set_threshold.preferred_set(7) == 0, "equally close thresholds favor the larger set")
	check(set_threshold.preferred_set(0) == 1, "replacing a piece accounts for its removal before targeting")
	var set_rolls := 0
	var matching := 0
	for i in 1000:
		var rolled_set := set_test.roll_player_set(1, 2)
		if rolled_set >= 0:
			set_rolls += 1
			if rolled_set == 1:
				matching += 1
	check(set_rolls > 350 and set_rolls < 550 and matching > set_rolls * 0.6, "set bias without changing overall set chance")
	var relief_test := Loot.new(112)
	relief_test.quiet = true
	for i in 30:
		relief_test.record_result(false)
	check(relief_test.loss_streak == 30 and relief_test.drought_materials == 6 and relief_test.live_wins == 0 and relief_test.live_pity_rewards == 0, "bounded relief for completed losses")
	check(relief_test.combat_assist() > 0.0 and relief_test.combat_assist() <= 0.10, "low win rate combat assistance")
	relief_test.record_result(true)
	check(relief_test.loss_streak == 0, "win resets loss streak")
	var saturated_relief := Loot.new(115)
	saturated_relief.quiet = true
	saturated_relief.loss_streak = Loot.COUNTER_LIMIT
	saturated_relief.record_result(false)
	check(saturated_relief.drought_materials == 0, "saturated streak does not repeat grants")
	relief_test.recent_win_rate = 1.0
	check(is_equal_approx(relief_test.combat_assist(), -0.10), "high win rate bounded challenge")
	var empty_claim := Loot.new(113)
	empty_claim.add_materials(100)
	var empty_before := empty_claim._snapshot()
	var zero_report := empty_claim.offline(0)
	check(empty_claim._snapshot() == empty_before and Value.integer(zero_report["drops"], -1) == 0, "zero duration claim leaves bank and counters untouched")
	var new_state := relief_test._snapshot()
	var new_copy := Loot.new(114)
	check(new_copy._restore(new_state) and new_copy._snapshot() == new_state, "budget and relief save roundtrip")
	var bad_budget := new_state.duplicate(true)
	bad_budget["automation"]["budget_spends"] = 3
	check(not new_copy._restore(bad_budget) and new_copy._snapshot() == new_state, "invalid budget rejected without mutation")
	var old_budget := new_state.duplicate(true)
	for key: String in ["budget_spends", "loss_streak", "drought_materials"]:
		(old_budget["automation"] as Dictionary).erase(key)
	check(new_copy._restore(old_budget) and new_copy.gear == relief_test.gear and new_copy.materials == relief_test.materials and new_copy.budget_spends == 0, "legacy budget migration retains gear and materials")
	# Advanced balance, reserve policy, live combat feedback and exploit bounds.
	var tuning := Loot.new(201)
	tuning.quiet = true
	var weights_total := 0.0
	for weight in Loot.RARITY_WEIGHTS:
		weights_total += weight
	check(is_equal_approx(weights_total, 1.0), "advanced rarity distribution normalized")
	tuning.dry_wins = 100
	check(is_equal_approx(tuning.drought_rarity_chance(), 0.15), "rarity drought chance capped")
	check(tuning.reserve_fraction() == 0.75, "old budget default before live observations")
	tuning.economy_samples = 20
	tuning.income_ema = 0.0
	check(is_equal_approx(tuning.reserve_fraction(), Loot.RESERVE_MIN), "scarce income reserves sooner")
	tuning.income_ema = 20.0
	check(is_equal_approx(tuning.reserve_fraction(), Loot.RESERVE_MAX), "healthy income bounded reserve")
	var original_gear := tuning.gear.duplicate()
	for i in 40:
		tuning.observe_combat(0.0, 0.9)
	check(tuning.effective_strategy() == 2 and tuning.gear == original_gear, "defence specialization from combat observations")
	for i in 40:
		tuning.observe_combat(0.8, 0.9)
	check(tuning.effective_strategy() == 1, "assault specialization from opponent HP")
	tuning.priority = 0
	check(tuning.strategy_name() == Loot.AFFINITIES[0], "manual priority overrides automatic specialization")
	var observed := tuning.combat_samples
	tuning.observe_combat(NAN, 0.5)
	tuning.offline(3600)
	check(tuning.combat_samples == observed, "invalid and offline observations ignored")
	check(Combat.loot_hit_cap(-1000000.0, 100000) == -3000.0, "signed healing resolution bounded")
	check(Combat.loot_damage(10, 10000000, NAN) == Combat.loot_damage(10, 10000000, 0.0), "invalid damage ratio neutral")
	check(is_nan(Arcade.health_fraction(10, 0)) and Arcade.health_fraction(150, 100) == 1.0, "health monitoring bounds")
	check(Arcade.health_quiet_next(119, false) == 120 and Arcade.health_quiet_next(120, false) == 120 and Arcade.health_quiet_next(120, true) == 0, "bounded health inactivity counter")
	var time_test := Loot.new(202)
	time_test.quiet = true
	time_test.record_result(false, 60.0)
	check(is_equal_approx(time_test.match_seconds, 111.0), "active fight duration excludes pauses")
	var tune_copy := Loot.new(203)
	check(tune_copy._restore(tuning._snapshot()) and tune_copy._snapshot() == tuning._snapshot(), "specialization roundtrip")
	var tune_bad := tuning._snapshot()
	tune_bad["automation"]["survival_ema"] = 1.5
	var tune_before := tune_copy._snapshot()
	check(not tune_copy._restore(tune_bad) and tune_copy._snapshot() == tune_before, "invalid combat feedback rejected transactionally")
	var tune_legacy := tuning._snapshot()
	for key: String in ["combat_samples", "survival_ema", "enemy_remaining_ema"]:
		(tune_legacy["automation"] as Dictionary).erase(key)
	check(tune_copy._restore(tune_legacy) and tune_copy.combat_samples == 0 and tune_copy.gear == tuning.gear, "legacy specialization migration")
	var bad_report_carry := tuning._snapshot()
	bad_report_carry["pending"]["win_carry"] = -0.1
	check(not tune_copy._restore(bad_report_carry), "invalid pending carry rejected")
	for tier in Loot.RARITIES.size():
		for i in 100:
			var rolled_mask := tuning.roll_bonus(tier)
			check(Loot._bit_count(rolled_mask) == (mini(4, 1 + tier / 2) if tier > 0 else 0) + (0 if tier < 4 else (1 if tier == 4 else 2)), "bounded distinct base and signature affix sampling")
	# Adaptive drop/affix, spending, and strict compatibility regression.
	var scaling_test := Loot.new(301)
	scaling_test.quiet = true
	scaling_test.gear[0] = 8.0
	check(scaling_test.drop_base(0, 2.0) == 8.0, "strong slot drops use its own current power")
	check(scaling_test.drop_base(1, 10000.0) <= Loot.DROP_CATCHUP_LIMIT, "weak slot catchup ceiling")
	scaling_test.dry_wins = 20
	check(is_equal_approx(scaling_test.drop_base(1, 0.0, true), Loot.DROP_PRESSURE_LIMIT), "bounded live drought power bonus")
	check(scaling_test.drop_base(1, 0.0) == 0.0, "offline anchor excludes live drought")
	scaling_test.priority = 2
	var selected_affixes := 0
	for i in 1000:
		var generated := scaling_test.roll_player_bonus(2)
		check(Loot._bit_count(generated) == 2, "biased affix count unchanged")
		if generated & 4:
			selected_affixes += 1
	check(selected_affixes > 430, "manual affix specialization statistically favored")
	var additive_bias := Loot.new(9601)
	additive_bias.quiet = true
	additive_bias.priority = 2 # DEF already retained; HP is the next useful base bit.
	var added_hp := 0
	for draw in 1000:
		var additive_mask := additive_bias.roll_player_bonus(2, 4)
		check(Loot._bit_count(additive_mask) == 2, "additive specialization preserves base roll count")
		if additive_mask & 1:
			added_hp += 1
	check(added_hp > 430, "additive bias favors a missing affix instead of retained DEF")
	for draw in 40:
		var signature_mask := additive_bias.roll_player_bonus(5, 127)
		check(Loot._bit_count(signature_mask & 127) == 3 and Loot._bit_count(signature_mask & ~127) == 2, "fully unlocked base pool keeps natural signature rolls")
	scaling_test.gear_rarity[1] = 6
	scaling_test.gear_bonus[1] = 1
	check(scaling_test.craft_mask(1) == 5 and scaling_test.gear_bonus[1] == 1, "divine preview adds preferred bit without mutation")
	var preview_rng := scaling_test.rng.state
	check(scaling_test.craft_affix_preview(1) == "DEF" and scaling_test.craft_affix_preview(0).is_empty() and scaling_test.craft_affix_preview(-1).is_empty(), "craft preview names the actual next affix only")
	check(scaling_test.rng.state == preview_rng and scaling_test.gear_bonus[1] == 1, "craft preview does not consume RNG or mutate equipment")
	scaling_test.economy_samples = 20
	scaling_test.income_ema = Loot.ECONOMY_TARGET
	var prior_reserve := scaling_test.reserve_fraction()
	for i in 30:
		scaling_test.observe_spending(20)
	check(scaling_test.reserve_fraction() < prior_reserve and scaling_test.reserve_fraction() >= Loot.RESERVE_MIN, "spending pressure protects reserves")
	var spend_samples := scaling_test.spending_samples
	scaling_test.offline(3600)
	check(scaling_test.spending_samples == spend_samples, "offline spending does not bias live economy")
	var scale_copy := Loot.new(302)
	check(scale_copy._restore(scaling_test._snapshot()) and scale_copy._snapshot() == scaling_test._snapshot(), "spending feedback save roundtrip")
	var invalid_spend := scaling_test._snapshot()
	invalid_spend["automation"]["spend_ema"] = NAN
	var stable_spend := scale_copy._snapshot()
	check(not scale_copy._restore(invalid_spend) and scale_copy._snapshot() == stable_spend, "invalid spending feedback rejected")
	var legacy_spend := scaling_test._snapshot()
	for key: String in ["spend_ema", "spending_samples"]:
		(legacy_spend["automation"] as Dictionary).erase(key)
	check(scale_copy._restore(legacy_spend) and scale_copy.gear == scaling_test.gear and scale_copy.materials == scaling_test.materials and scale_copy.spending_samples == 0, "legacy spending default preserves progression")
	check(Combat.loot_heal(1, 1000, 0.15) == 0, "no fractional damage healing inflation")
	check(Combat.loot_hit_cap(-100.0, 99) == -2.0 and Combat.loot_hit_cap(100.0, 99) == 64.0, "integer damage and heal caps")
	_check_combat_progression()
	_check_popup()
	print("NEAT loot smoke: %d failures" % failures)
	quit(0 if failures == 0 else 1)

## Keep the UI dependency out of the SceneTree script's compile-time graph.
## The actual view is still instantiated and exercised after autoload startup.
func _check_popup() -> void:
	var view_script := load("res://presentation/screens/neat_loot_view.gd") as GDScript
	if view_script == null or not view_script.can_instantiate():
		check(false, "native menu script compiles")
		return
	check(true, "native menu script compiles")
	var popup_fixture := Loot.new(999)
	popup_fixture.pending = {"wins": 17}
	var popup_view := view_script.new() as Control
	if popup_view == null:
		check(false, "instantiate offline popup")
		return
	var popup_host := Control.new()
	popup_host.size = Vector2(960.0, 720.0)
	root.add_child(popup_host)
	popup_host.add_child(popup_view)
	# Use Object.call on the typed Control rather than a Variant receiver.
	# The fixture is memory-only: no HUD assets, saves or neural agents.
	popup_view.call("setup", null, null, popup_fixture)
	check(popup_view.visible and not popup_fixture.pending.is_empty(), "offline popup starts open")
	popup_fixture.notify("OLD NOTICE", 6)
	popup_fixture.notification_tick = Time.get_ticks_msec() - 5000
	popup_view.call("_process", 0.0)
	check(Value.number(popup_view.get("notice_alpha"), -1.0) == 0.0, "expired notice is not restarted by late rendering")
	var layout_result: Variant = popup_view.call("native_layout_ok")
	check(Value.flag(layout_result), "native glyph fit includes full final glyph and stays inside cell")
	popup_view.call("_process", 120.0)
	var toggle_key := InputEventKey.new()
	toggle_key.pressed = true
	toggle_key.keycode = KEY_U
	popup_view.call("handle", toggle_key)
	check(popup_view.visible and not popup_fixture.pending.is_empty(), "offline popup is not implicitly dismissed")
	var continue_key := InputEventKey.new()
	continue_key.pressed = true
	continue_key.keycode = KEY_ENTER
	var consumed: Variant = popup_view.call("handle", continue_key)
	check(Value.flag(consumed), "offline continue input consumed")
	check(not popup_view.visible and popup_fixture.pending.is_empty(), "manual continue acknowledges offline report")
	popup_view.call("_process", 0.0)
	check(Value.number(popup_view.get("notice_alpha"), -1.0) == 0.0, "expired notice stays hidden after closing report")
	popup_host.free()

## In-memory integration fixture. No converted ROM, neural agent or disk save.
## Uses the same profile application, damage resolution and regeneration as Arcade.
func _check_combat_progression() -> void:
	var starter := Loot.new(740)
	var upgraded := Loot.new(740)
	var final_stage := Loot.new(740)
	upgraded.gear.fill(0.5)
	upgraded.gear_bonus.fill(96) # critical chance and drain
	starter.new_enemy(0)
	upgraded.new_enemy(0)
	final_stage.new_enemy(9)
	check(starter.enemy == upgraded.enemy and starter.enemy_affix == upgraded.enemy_affix and starter.enemy_bonus == upgraded.enemy_bonus, "same encounter independent of player's equipped power")
	check(Loot.mean_power(final_stage.enemy) > Loot.mean_power(starter.enemy) + 0.5, "final stage is stronger than opening stage")
	check(Loot.stage_power(0, 100000) > Loot.stage_power(0, 0) and Loot.stage_power(0, 100000) <= 0.45, "slow career challenge is bounded")
	var base := 100 * 65536
	var original := FightState.new(FightTables.new(), RuleSet.original())
	var equipped_fight := FightState.new(FightTables.new(), RuleSet.original())
	for state: FightState in [original, equipped_fight]:
		state.mode = GameMode.ARCADE
		state.round_state = RoundState.FIGHT
		for side in 2:
			state.fighters[side].health_max = base
			state.fighters[side].health = base
	starter.apply_profile(original)
	upgraded.apply_profile(equipped_fight)
	check(original.fighters[0].health_max == base, "no equipment leaves player maximum HP unchanged")
	check(equipped_fight.fighters[0].health_max > base and equipped_fight.fighters[0].health == equipped_fight.fighters[0].health_max, "HP gear increases actual full health")
	check(equipped_fight.fighters[1].health_max == original.fighters[1].health_max, "player upgrade does not change enemy maximum HP")
	var prior_max := equipped_fight.fighters[0].health_max
	var player := equipped_fight.fighters[0]
	var enemy := equipped_fight.fighters[1]
	player.health = prior_max / 2
	var half_health := player.health
	upgraded.apply_profile(equipped_fight)
	check(player.health_max == prior_max and player.health == half_health, "repeated round profile never compounds HP or heals")
	var previous_fraction := float(player.health) / float(player.health_max)
	upgraded.gear[0] += 0.5
	upgraded.apply_profile(equipped_fight)
	check(player.health_max > prior_max and absf(float(player.health) / float(player.health_max) - previous_fraction) < 0.000001, "manual HP upgrade preserves current health fraction")
	var base_attack := Combat.loot_damage(10, original.fighters[1].health, Combat.loot_ratio(original.loot_attack[0], original.loot_guard[1]))
	var equipped_attack := Combat.loot_damage(10, enemy.health, Combat.loot_ratio(equipped_fight.loot_attack[0], equipped_fight.loot_guard[1]))
	var base_received := Combat.loot_damage(10, original.fighters[0].health, Combat.loot_ratio(original.loot_attack[1], original.loot_guard[0]))
	var equipped_received := Combat.loot_damage(10, player.health, Combat.loot_ratio(equipped_fight.loot_attack[1], equipped_fight.loot_guard[0]))
	check(equipped_attack > base_attack and equipped_received < base_received, "weapon and defence change actual damage calculations")
	var critical_attack := Combat.loot_damage(10, enemy.health, Combat.loot_ratio(equipped_fight.loot_attack[0], equipped_fight.loot_guard[1], Combat.loot_critical_bonus(equipped_fight.loot_critical[0])))
	check(critical_attack > equipped_attack, "critical power increases unguarded damage")
	var base_crits := 0
	var gear_crits := 0
	for roll in 100:
		base_crits += int(Combat.loot_critical_roll(roll, 0.0))
		gear_crits += int(Combat.loot_critical_roll(roll, equipped_fight.loot_critical_chance[0]))
	check(base_crits == 5 and gear_crits > base_crits and gear_crits <= 100, "critical chance affixes increase deterministic hit probability")
	var enemy_before := enemy.health
	var player_before := player.health
	Combat.resolve_loot_hit(equipped_fight, enemy, critical_attack, critical_attack, 1)
	check(enemy.health < enemy_before and equipped_fight.loot_last_hit[1] == enemy_before - enemy.health and equipped_fight.loot_damage_total[1] == enemy_before - enemy.health, "telemetry measures actual resolved damage")
	check(player.health > player_before and equipped_fight.loot_heal_total[0] == player.health - player_before and equipped_fight.loot_critical_hits[0] == 1 and equipped_fight.loot_last_critical[1] == 1, "lifesteal and critical telemetry use actual resolution")
	var healed_before := equipped_fight.loot_heal_total[0]
	Combat.resolve_loot_hit(equipped_fight, enemy, 10000.0, 0.0, 0)
	check(equipped_fight.loot_heal_total[0] == healed_before, "chip and non-direct damage cannot grant lifesteal")
	player.health = player.health_max / 2
	player_before = player.health
	healed_before = equipped_fight.loot_heal_total[0]
	upgraded.regenerate(equipped_fight)
	check(player.health > player_before and equipped_fight.loot_heal_total[0] - healed_before == player.health - player_before, "passive regeneration changes actual health and telemetry")
	player.health = 0
	upgraded.regenerate(equipped_fight)
	check(player.health == 0, "regeneration cannot revive a KO")
	check(Loot.hp_multiplier(0.0) == 1.0 and Loot.hp_multiplier(1.0) < Loot.hp_multiplier(10.0) and Loot.scaled_health(base, 10.0) > base * 4 and Loot.scaled_health(base, 1.0e300) <= Loot.MAX_FIXED_HP, "bounded monotonic maximum HP progression")
	check(Loot.combat_log(0.0) == 0.0 and Loot.combat_log(1.0) < Loot.combat_log(10.0) and Loot.combat_log(1.0e300) > Loot.combat_log(10.0) and is_finite(Loot.combat_log(1.0e300)), "uncapped finite monotonic combat progression")
	check(Combat.loot_critical_bonus(10.0) > Combat.loot_critical_bonus(1.0) and Combat.loot_critical_bonus(10.0) > 0.75, "critical power has no artificial ceiling")
	var certain_crits := 0
	for roll in 100:
		certain_crits += int(Combat.loot_critical_roll(roll, 0.95))
	check(certain_crits == 100, "probability ceiling is certainty rather than 50 percent")
	check(Loot.regen_fraction(1.0) < Loot.regen_fraction(2.0) and Loot.regen_fraction(1.0e300) <= Loot.REGEN_PER_FRAME, "regen grows smoothly up to anti-stalemate rate")
	check(Combat.loot_damage(10, base, 1000.0) == float(base) and Combat.loot_hit_cap(float(base), base) < float(base), "unbounded stat still has safe actual hit limit")
	check(Loot.scaled_health(base, 1.0e300) <= Loot.MAX_FIXED_HP and Loot.resize_health(0, base, base * 4) == 0, "extreme HP remains safe and cannot revive")
	# Mimic the actual fighter-load boundary: original maximum is installed again.
	equipped_fight.loot_base_health.clear()
	player.health_max = base
	player.health = base
	enemy.health_max = base
	enemy.health = base
	upgraded.apply_profile(equipped_fight)
	check(player.health_max <= Loot.MAX_FIXED_HP and equipped_fight.loot_base_health[0] == base, "fighter reload recaptures original base HP")
	check(original.loot_damage_total[0] == 0 and original.loot_damage_total[1] == 0, "combat counters isolated between fights")
