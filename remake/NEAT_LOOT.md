# NEAT Arcade loot and offline rewards

Run the existing Setup.bat and NEAT Arcade shortcut. U opens/closes equipment;
Tab/Left/Right switches player/opponent; Up/Down selects a slot; C crafts the
selected player item; P cycles stat priority; H shows lifetime loot and recent
history. Mouse clicks select rows or the craft area. Enter/Space or Continue
dismisses the offline report. These screens pause the fight. Headless sessions
log the offline report and retain it for the next graphical launch.

## Loot RPG
Eight global slots automatically keep the highest-scoring item. Scores include
base power, the existing 15% affinity preference, small rarity/affix bonuses,
and matching-set preference. Common, Uncommon, Rare, Epic, Legendary, Mythic,
and Divine normal-drop probabilities are 55%, 28%, 12%, 4%, 0.9%, 0.09%, and
0.01%; rarity power multipliers are 1, 1.10, 1.25, 1.5, 1.9, 2.5, and 4.
Uncommon and above roll up to four distinct bonus affixes: HP, ATK, DEF, REGEN,
CRIT (each +8% stat), critical chance (+2.5 percentage points), or lifesteal
(2.5% of damage dealt). Critical chance tops out at 35% total and lifesteal at
25%. These affect NEAT combat only, including copied fight states.
Rare and better have a 45% chance of a set: Iron (HP/DEF), Fury (ATK/CRIT),
Spirit (REGEN/lifesteal). Matching 2/4/8 pieces grant cumulative 10/25/50%
multipliers; Spirit also adds a small lifesteal bonus. Set pieces must be equipped.
Salvaging rejected and displaced items awards 1 + rarity index materials.
Crafting costs 12 + 8 per rarity index and increases the selected item's power
by 15% without rerolling its attributes. Materials have a numeric safety limit;
gear power remains log-scaled without a designed tier ceiling.

Normal live wins have a 12% drop and independent 2% steal chance. A 5% boss
encounter chance creates stronger opponents (150–250% mean gear power), Epic
or better enemy metadata, a guaranteed Epic-or-better drop on victory and 20%
steal chance. Other enemies use 75–125% mean power. After 20 live wins without
an equipment improvement, a pity roll targets the weakest slot. Bosses are
enhanced existing opponents, not new fighter models.

Offline estimates use previous win rate at 25% efficiency and 0.75% drop
chance per estimated victory. Rarity counts and salvage are aggregated by slot
and rarity, with one representative maximum roll per group; affixes and sets
are sampled, not exhaustively optimized. No neural matches, generations or
brain saves are simulated offline. Reports include rare-or-better drops,
materials, and power changes. Offline time has no designed duration cap.

## Persistence
The existing Documents/Tekken3/neat_loot_v1.json (or configured NEAT save
directory) retains its filename. Version 1 power, affinity, XP, counters and
pending report migrate to version 2 with neutral metadata. Before migration,
the original document is copied to neat_loot_v1.json.pre-rpg.bak, which is
never intentionally replaced. Unknown or invalid saves disable loot writes;
the user can recover manually. Atomic writes use SaveStore and full float
precision. Use one persistent instance at a time. --neat-fresh does not read
or write loot saves. Brain checkpoints and original game memory cards are
unchanged. Older game versions cannot read the version 2 file; the migration
backup remains available.

## Smoke test
```
godot --headless --path remake --script res://tests/neat_loot_smoke.gd
```
Windows Setup runs this and the existing NEAT smoke test before creating
shortcuts. The loot test does not construct a neural agent or open brain files.
