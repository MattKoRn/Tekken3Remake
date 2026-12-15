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
weighted recent win rate (5% per match) and rotates Balanced, Assault, Guard,
and Sustain every 40 live matches. Explicit manual stat priority overrides rotation. This is a heuristic, not a learned build policy or global inventory
search. Rejected and displaced gear is immediately salvaged.

Common, Uncommon, Rare, Epic, Legendary, Mythic and Divine normal-drop
probabilities are 54%, 28%, 12.5%, 4.3%, 1.05%, 0.135% and 0.015%; power multipliers
are 1, 1.12, 1.30, 1.60, 2.15, 3.0 and 4.8. Existing item power is not rescaled. Uncommon and above roll up to four
distinct bonus affixes: HP, ATK, DEF, REGEN, CRIT (+8% stat), critical chance
(+2.5 percentage points) or lifesteal (2.5% of damage dealt). Critical chance
tops out at 35% total and lifesteal at 15% of actual damage, with a second cap
of 3% maximum HP per hit resolution. Passive regeneration is limited to 1.5%
maximum HP per second at 60 Hz. These caps affect NEAT loot combat only. Rare and better have a 45% set
chance: Iron (HP/DEF), Fury (ATK/CRIT), Spirit (REGEN/lifesteal). Equipped
2/4/8-piece thresholds grant cumulative 10/25/50% multipliers; Spirit also
adds a small lifesteal bonus.

Normal live wins have an adaptive 8–22% drop chance (12% baseline), independent
2% steal chance, and drought assistance. Boss encounter chance ranges from
2.5–7.5% according to recent results; enemy power scales with corresponding equipped slots, using 0.70–1.05x for normal
opponents and 1.00–1.23x for bosses, before bounded performance adjustments.
Bosses use a separate 8%-weight win-rate EMA from actual boss matches, starting
at 50% for existing saves; the multiplier varies from 0.82 to 1.18. Offline wins
never update it. Relative enemy combat multipliers remain bounded. At hit resolution the NEAT-only
attack/guard log ratio is limited to -0.60..+0.60, with critical bonus at most
0.30 and final ratio at most +0.75. One hit resolution cannot remove more than
45% maximum HP (except the minimum one fixed-point unit). Ordinary Tekken modes
retain their existing damage path. Boss victories guarantee Epic-or-better
drops and have 20% steal chance. Encounter-start boss difficulty scales reward
power up to +18%, gives up to 9% extra Legendary-floor chance, and grants 2–6
salvage materials on victory. Easier bosses retain the base rewards. After 20 live wins without a drop improvement
a pity roll targets the weakest slot and preserves its affixes, set and rarity.
At extreme floating-point magnitudes it uses a representable increment; if no
finite increment is possible the pity remains due. Bosses are enhanced existing opponents.

Salvage yields 1 + rarity index materials. Auto-crafting spends 12 + 6 per
rarity index for +15% power (+25% at Divine), choosing marginal whole-build gain
per material with up to 75% preference for lagging slots. Divine crafts add one
missing affix until all seven are unlocked, retaining existing affixes and sets.
Fusion spends 36 + 24 per current rarity index to promote equipped gear by
one tier, retaining all its affixes and set and adding a bonus roll and power.
Divine remains the top rarity but power has no designed tier ceiling. Fusion
gets first priority when affordable; after two automatic crafts per promotion,
the system reserves materials for the next fusion; it also reserves once the
bank reaches 75% of the cheapest eligible fusion. After 20 actual matches,
a bounded material-income EMA can discount craft/fusion costs by up to 25%
when earnings are low. Prices never exceed the original costs; offline claims
do not change the economy EMA. Auto-equip requires a small
positive whole-build improvement and protects near-complete sets. Live drops
sometimes favor the weaker of two randomly sampled slots; both live and offline
normal drop bases are capped at the selected slot plus 0.50 log-power to avoid
runaway cross-slot scaling from one unusually powerful item. Up to 64 actions run per
match or offline claim; surplus remains saved for subsequent matches.

## Offline rewards

Offline wins are estimated from previous win rate at 25% efficiency, normal
drops at 0.75% and separate Epic-or-better boss rewards at 0.15% per estimated
win. Fractional estimated wins and the offline pity drought carry across claims.
Rarity counts/salvage are aggregated by slot and rarity; up to three representative
maxima per group improve affix/set selection while bounding work independently of
duration. Small groups sample individual rolls. After 200 accumulated estimated
wins with no upgrade, one pity reward is attempted. The lifetime salvage count
includes every rejected item in each batch.
Crafting and fusion run on the resulting materials. This is a bounded
approximation, not a frame-by-frame replay; no offline duration cap and no
offline neural matches, generations or checkpoint writes. Offline boss and pity
counts are separate from actual live victories. Reports include craft/fusion
counts, gross credited materials, spending, net material change, pity and power
change. Gross totals exclude materials lost to the bank cap; older reports keep
their net totals without inventing unavailable gross numbers; the graphical report automatically
continues after 15 seconds (Enter/Space also dismisses). Headless retains the
report for the next graphical launch.

U opens/closes equipment; Tab/Left/Right switches player/opponent; Up/Down selects
a slot; C manually crafts; P cycles AUTO or explicit priorities; H opens history.
Manually opened menus still pause gameplay. Legendary, Mythic and Divine drops
and promotions display a short fading/sliding notification that never pauses play.
Only one notice is retained, preferring higher rarity during a short burst.
Whole-log average power milestones celebrate newly crossed powers of ten once;
existing saves start at their current milestone without replaying old rewards.

## Persistence and supervision

The existing Documents/Tekken3/neat_loot_v1.json (or configured save directory)
retains its filename and version-2 schema, with optional automation counters.
New boss samples, fractional offline wins, economy, milestones and offline drought fields default safely
when absent. No existing equipment, counters or stored brain data are reset.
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
The shared Arcade watchdog warns after 5 active minutes and stops after 20
active minutes without a completed match. Intentional pause frames are excluded;
no artificial match results or brain resets are generated. Graphical mode exits
through its existing shutdown path; Headless Arcade restarts after abnormal runtime exits, with backoff and a stop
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
A 5,000-match seeded synthetic stress loop also covers boss adaptation, offline
accounting, Divine crafting, rotation, healing bounds and a save roundtrip.
The audit also checks economy bounds, boss reward scaling, damage caps, watchdog
pause/reset, milestone persistence, legacy defaults and offline gross accounting.
Baseline profiles are reused during candidate scans, identical offers and unaffordable
fusion scans are skipped, history and notices are bounded,
and empty material banks skip upgrade scans. It does not construct a neural agent
or open brain files. Close other game/training instances before updating.
