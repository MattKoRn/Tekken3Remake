# NEAT Arcade loot and offline rewards

Run Setup.bat to refresh the three desktop shortcuts. Arcade Auto-Play and
Headless Auto-Play share the same equipment and checkpoint with the existing
training modes. Headless Auto-Play restarts failed Arcade runs with bounded
backoff; Competitive Training does not use the loot RPG.

## Automated loot RPG

Eight global slots retain one equipped item each. A candidate is evaluated
against the full equipped combat profile, including health, attack, defence,
regeneration, critical power, critical chance, lifesteal and active set
thresholds. The neutral AUTO priority adjusts stat weights using an exponentially
weighted recent win rate (5% per match); explicit manual stat priority remains
available. This is a heuristic, not a learned build policy or global inventory
search. Rejected and displaced gear is immediately salvaged.

Common, Uncommon, Rare, Epic, Legendary, Mythic and Divine normal-drop
probabilities are 54%, 28%, 12.5%, 4.3%, 1.05%, 0.135% and 0.015%; power multipliers
are 1, 1.12, 1.30, 1.60, 2.15, 3.0 and 4.8. Existing item power is not rescaled. Uncommon and above roll up to four
distinct bonus affixes: HP, ATK, DEF, REGEN, CRIT (+8% stat), critical chance
(+2.5 percentage points) or lifesteal (2.5% of damage dealt). Critical chance
tops out at 35% total and lifesteal at 25%. Rare and better have a 45% set
chance: Iron (HP/DEF), Fury (ATK/CRIT), Spirit (REGEN/lifesteal). Equipped
2/4/8-piece thresholds grant cumulative 10/25/50% multipliers; Spirit also
adds a small lifesteal bonus.

Normal live wins have an adaptive 8–22% drop chance (12% baseline), independent
2% steal chance, and drought assistance. Boss encounter chance ranges from
2.5–7.5% according to recent results; enemy power scales with corresponding equipped slots, using 0.70–1.05x for normal
opponents and 1.08–1.32x for bosses, with a bounded performance adjustment.
Relative enemy combat multipliers are bounded to limit extreme matchups. Boss victories guarantee Epic-or-better
drops and have 20% steal chance. After 20 live wins without a drop improvement
a pity roll targets the weakest slot and preserves its affixes, set and rarity.
At extreme floating-point magnitudes it uses a representable increment; if no
finite increment is possible the pity remains due. Bosses are enhanced existing opponents.

Salvage yields 1 + rarity index materials. Auto-crafting spends 12 + 6 per
rarity index for +15% power, choosing marginal whole-build gain per material.
Fusion spends 36 + 24 per current rarity index to promote equipped gear by
one tier, retaining all its affixes and set and adding a bonus roll and power.
Divine remains the top rarity but power has no designed tier ceiling. Fusion
gets first priority when affordable; after two automatic crafts per promotion,
the system reserves materials for the next fusion; it also reserves once the
bank reaches 75% of the cheapest eligible fusion. Auto-equip requires a small
positive whole-build improvement and protects near-complete sets. Up to 64 actions run per
match or offline claim; surplus remains saved for subsequent matches.

## Offline rewards

Offline wins are estimated from previous win rate at 25% efficiency, normal
drops at 0.75% and separate Epic-or-better boss rewards at 0.15% per estimated
win. Rarity counts/salvage are aggregated by slot and rarity with representative
maximum rolls; affixes/sets are sampled, not exhaustively optimized. A long
absence with at least 200 estimated wins and no upgrade gets one pity reward.
Crafting and fusion run on the resulting materials. This is a bounded
approximation, not a frame-by-frame replay; no offline duration cap and no
offline neural matches, generations or checkpoint writes. Offline boss and pity
counts are separate from actual live victories. Reports include craft/fusion
counts and net material change in the log; the graphical report automatically
continues after 15 seconds (Enter/Space also dismisses). Headless retains the
report for the next graphical launch.

U opens/closes equipment; Tab/Left/Right switches player/opponent; Up/Down selects
a slot; C manually crafts; P cycles AUTO or explicit priorities; H opens history.
Manually opened menus still pause gameplay.

## Persistence and supervision

The existing Documents/Tekken3/neat_loot_v1.json (or configured save directory)
retains its filename and version-2 schema, with optional automation counters.
Version-1 migration retains the existing .pre-rpg.bak; first upgrade of a v2
document creates .pre-auto.bak without replacing an existing backup. Unknown or
invalid loot saves disable writes. Loot-only atomic writes retain a verified temporary file on rename failure and
recover it before another write. Full float precision is retained; new counters
saturate at 9 quadrillion without lowering older values. Invalid report and affinity
fields are rejected. Shared checkpoint storage is unchanged. --neat-fresh does not read or write loot saves. No changes to brain
serialization or checkpoint migration. Ordinary live training still uses
the existing checkpoint-saving code.

All refreshed Windows shortcuts use one exclusive launcher lock in the save
directory. Existing directly launched Godot sessions using the same explicit
save directory are checked when possible; use only the supplied shortcuts.
Headless Arcade restarts after abnormal runtime exits, with backoff and a stop
after five consecutive short failures. Exit 2 (assets or persistence unsafe)
stops immediately. Normal exits stop; Ctrl+C ends supervision. Logs are under
neat_logs. The launcher does not delete, restore or rewrite brain files.

## Smoke test

```
godot --headless --path remake --script res://tests/neat_loot_smoke.gd
```

Setup runs this and the existing NEAT smoke test before refreshing shortcuts.
The loot smoke test includes seeded rarity sampling, extreme pity, strict restore
and counter regression checks. It uses in-memory gear and a unique temporary
loot-only save directory to exercise interrupted-write recovery and reopening.
It does not construct a neural agent or open brain files. Close other game/training instances before updating.
