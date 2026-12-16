# NEAT Arcade loot and offline rewards

Run Setup.vbs (hidden) or Setup.bat (diagnostics) to refresh the four desktop shortcuts. Arcade Auto-Play and
Headless Auto-Play share the same equipment and checkpoint with the existing
training modes. Both Arcade shortcuts restart failed runs with bounded
backoff; Competitive Training does not use the loot RPG.

## Automated loot RPG

Equipment item levels are derived from existing stored item log-power: level 1
at neutral power, then one level per 0.025 log-power (about 5.9% power).
Drops, crafting, fusion and pity upgrades therefore raise item level whenever
they cross a threshold, without an item-level cap or new save fields. Lower
power replacements may still be accepted when their affixes/set improve the
whole build. Item levels appear beside each slot and on the best offline drop.
Very large levels use compact notation; finite floating-point precision remains.

Lifetime XP now derives an uncapped RPG level directly from the existing saved
logarithmic XP total. Level 1 starts at zero XP, level 2 at 100 XP, level 3 at
210 XP; each subsequent level costs 10% more XP than the preceding one.
Live victories grant 25 base XP, offline victories 8 base XP, both multiplied by
`1 + total XP / 1000` and a stage factor of 1.00–1.45; live boss victories
also grant 25% more XP. Losses grant no XP. This replaces gear-scaled XP income
without changing previously earned XP. Equipment and history show level and
progress; offline reports show levels before and after the claim. Level and XP
use logarithmic arithmetic, with only floating-point precision limits rather
than a gameplay level cap.

Eight global slots retain one equipped item each. A candidate is evaluated
against the full equipped stat profile, including health, attack, defence,
regeneration, critical power, critical chance, lifesteal and active set
thresholds. The neutral AUTO priority adjusts stat weights using an exponentially
weighted recent win rate (5% per match) and rotates Balanced, Assault, Guard,
and Sustain every 40 live matches. After 12 actual end-of-match health samples,
low survival or high remaining opponent HP can override rotation with Guard,
Assault or Sustain. A bounded 8%-weight EMA records final HP fractions only;
manual priorities override all automatic specialization. When manual priority or
combat feedback is available, 35% of nonempty player affix rolls attempt to
include a preferred useful affix without increasing roll count. Additive fusion
and pity rolls exclude already unlocked bits from the preferred-affix choice
and replace a redundant base roll first when possible. Opponent rolls remain
uniform. Divine crafting adds a preferred missing bit without removing any
existing ones. This is a heuristic, not a learned build policy or global inventory
search. Rejected and displaced gear is immediately salvaged.

Common, Uncommon, Rare, Epic, Legendary, Mythic and Divine normal-drop
probabilities are 52%, 29%, 13%, 4.5%, 1.3%, 0.18% and 0.02%; power multipliers
are 1, 1.12, 1.30, 1.60, 2.15, 3.0 and 4.8. Existing item power is not rescaled. Uncommon and above roll up to four
distinct base bonus affixes: HP, ATK, DEF, REGEN, CRIT (+8% stat), critical chance
(+4 percentage points) or lifesteal (4% of damage dealt). Legendary adds one
signature affix, Mythic and Divine add two distinct signatures, selected from:
Titan (+12% raw HP/DEF multipliers), Fury (+12% ATK/CRIT), Vamp (+12% REGEN
and +6 percentage points lifesteal), and Precision (+8% ATK and +6 percentage
points critical chance). Signatures modify existing stats and respect existing
combat safety bounds. Base affix bias never removes a signature from a roll.
Legendary+ reforge/fusion and Divine crafting can add eligible missing signatures;
existing affix bits retain their original meanings. Critical chance
has only the natural 100% probability ceiling (37% from eight chance affixes);
lifesteal can return up to 100% of actual damage, with a fight-integrity
limit of 12% maximum HP per hit resolution. Drain applies only to actual unguarded
opponent hit damage; self-damage, signed extra events and chip alone cannot heal
the attacker. Signed loot healing per resolution is also capped at 3% maximum HP.
Healing and damage cap conversions round down in fixed-point units; lifesteal
cannot exceed remaining HP room and malformed regen arrays are ignored. Passive regeneration grows smoothly toward 8%
maximum HP per second at 60 Hz, a retained anti-stalemate limit. These caps affect NEAT loot combat only. Rare and better have a 45% set
chance: Iron (HP/DEF), Fury (ATK/CRIT), Spirit (REGEN/lifesteal). Equipped
2/4/8-piece thresholds grant cumulative 10/25/50% multipliers; Spirit also
adds a small lifesteal bonus. Player loot and new fusion set rolls retain the
45% set chance, but 65% of successful set rolls target the closest threshold
(first by missing pieces, then by larger set size) when
possible. Existing set membership is never rewritten by this targeting.

Normal live wins have an adaptive 15–40% drop chance (25% baseline), independent
2% steal chance, and drought assistance. The first real win and every fifth win
in an upgrade drought guarantee a normal drop roll (not a guaranteed upgrade).
Every tracked drop, including auto-salvaged Common items, is logged and visible. From six dry wins, a separate Rare-floor
chance rises by 1.25 percentage points per additional dry win, capped at 15%.
Ordinary base rarity weights remain normalized; existing gear is not rescaled. Boss encounter chance ranges from
2.5–7.5% according to recent results. Opponent gear is now independent of the
player's equipment: log power increases by 0.10 per Arcade stage (0–9) plus
a slow lifetime-live-win bonus (maximum 0.45), with independent 0.85–1.12x
slot rolls. Random elite bosses receive an extra 0.18 log power and the final
two stages another 0.12. Bosses use a separate 8%-weight win-rate EMA from
actual boss matches, starting at 50% for existing saves; the multiplier varies
from 0.82 to 1.18. Offline wins never update it. Stored item logs and save
formats are unchanged. Combat uses a monotonic logarithmic curve without the
previous fixed positive attack/critical ceilings or 4x HP ceiling. Actual HP
is limited by the fixed-point engine safety bound (0x07FFFFFF units), and
defence retains a 1% incoming ordinary hit multiplier floor. Reapplication
preserves the current HP fraction and never compounds a prior maximum. Each
fighter load, including True Ogre, recaptures original HP. Damage is computed
in log space before conversion, with no artificial positive damage or
critical multiplier cap. One hit resolution cannot remove more than 65%
maximum HP (except the minimum one fixed-point unit). Regeneration is independent of enemy attack. Ordinary
Tekken modes retain their existing damage path. A bounded +/-0.10 log-power adjustment to
enemy attack/guard at encounter setup uses recent actual win rate (half strength
for bosses), without altering saved gear. Every ten consecutive completed losses
credits 1–3 salvage materials; no wins or pity rewards are fabricated. Boss victories guarantee Epic-or-better
drops and have 20% steal chance. Encounter-start boss difficulty scales reward
power up to +18%, gives up to 9% extra Legendary-floor chance, and grants 2–6
salvage materials on victory. Easier bosses retain the base rewards. After 12–20 live wins without a drop improvement (depending on recent win rate
and drought), or 80 active matches without an upgrade on the next victory,
a pity roll targets the weakest slot and preserves its affixes, set and rarity.
Equal-power catch-up and pity targets prefer lower rarity, then fewer affixes.
Pity rolls new affixes and set eligibility at the retained or promoted rarity,
while preserving the original random power calculation and minimum gain.
At extreme floating-point magnitudes it uses a representable increment; if no
finite increment is possible the pity remains due. Bosses are enhanced existing opponents.

Salvage yields 1 + rarity index materials. Bare starter slots grant no salvage;
a displaced set piece still grants salvage even at zero stored log-power. Auto-crafting spends 12 + 6 per
rarity index for +15% power (+25% at Divine), choosing marginal whole-build gain
per material with up to 100% preference for lagging slots. Small positive
craft gains remain eligible in advanced builds; near ties favor weaker slots. Divine crafts add one
missing affix until all eleven are unlocked, retaining existing affixes and sets.
At the floating-point power limit, Divine crafting remains available only when
a missing affix provides a real build-score gain; these affix-only purchases
use the ordinary material cost and the button does not claim a power increase.
Divine craft history and live affix notices identify the actual added affix;
affix-only crafts are distinguished from power-increasing crafts. Fully unlocked
Divine gear skips unnecessary affix preview scoring.
Fusion spends 36 + 24 per current rarity index to promote equipped gear by
one tier, retaining all its affixes and set and adding a bonus roll and power.
If the roll adds no new affix, fusion picks one missing eligible affix at random
unless the promoted item's entire affix pool is already unlocked.
Divine remains the top rarity but power has no designed tier ceiling. Fusion
gets first priority when affordable. Selection estimates the average gain of
one missing eligible affix in addition to the power increase, without rolling
RNG; actual promotions may grant multiple affixes. When a new signature is
guaranteed, the preview averages eligible missing signatures rather than base affixes. Between promotions, the budget compares
craft and reforge combat gain per material, allows at most two automatic spends,
and reserves once the bank reaches 65–85% of the cheapest representable fusion
(75% before 20 live samples). Scarce income starts saving earlier; healthy income
allows more flexible spending, with the same two-spend limit. After 20 spending
observations, sustained live spending above income can move the reserve threshold
up to five percentage points earlier, within existing 65–85% limits. Successful
manual crafting and reforging also contribute one spending observation per
purchase; automatic spending is counted once per live match. Offline claims
never train these income/spending statistics.
The new quota resets on fusion instead of relying on lifetime totals. If no
fusion can be represented, ordinary upgrades are not blocked. After 20 actual matches,
a bounded material-income EMA can discount craft/fusion costs by up to 25%
when earnings are low. Prices never exceed the original costs; offline claims
do not change the economy EMA. Auto-equip requires a small
positive whole-build improvement and protects near-complete sets. Replacing a
higher-rarity item requires an additional 0.008 build-score gain per lost tier;
rarity alone never causes an upgrade. Rare through Mythic equipment can be
automatically reforged up to one affix beyond its natural roll (including
signature affixes): caps of 3, 3, 5 and 6 respectively. Reforging never removes
a stat, set or item power.
Costs are 18 + 3 per rarity index before the economy discount. At most one
reforge per automation transaction, sharing the craft quota and fusion reserve. Live drops
favor the weaker of two randomly sampled slots with 25–60% probability, based
on the gap between mean and weakest power;
live normal drop bases are anchored to the selected slot, with at most +0.50
log-power of catch-up from the build mean, and a level/stage power floor plus a
small stage bonus. Live drought adds up to +0.12 inside the catch-up cap.
Ordinary offline drops instead use the defeated enemy's level and randomized
difficulty; only offline pity retains the guaranteed gear-relative upgrade. Up to 64 actions run per
match or offline claim; surplus remains saved for subsequent matches.

## Offline rewards

Offline fights are statistical simulations based on the equipped HP, attack,
defence, regeneration, critical power/chance, lifesteal and set bonuses against
one of ten equally likely stage-difficulty bands, with a small actual-win-rate
influence. Every RPG level above one adds 0.025 log-power (about 5.9% stored
power) to offline opponents, independent of equipped gear. Stage difficulty
adds 0–0.90 log-power plus the existing career bonus and late-stage bonus.
Marginalized win probabilities permit efficient batched simulation; representative
loot rolls sample the difficulty distribution conditional on victory. Ordinary
offline loot has the same RPG level contribution, 75% of the stage/career
contribution and the late-stage bonus, before its rarity and random power roll.
Higher difficulties give stronger potential loot, but lower win probabilities.
Offline XP uses the victory-weighted mean difficulty bonus.
Win odds are bounded at 15–85%; even very strong gear can lose. Each fight
takes four times the observed active live fight duration, with an eight-minute
minimum. Each loss consumes exactly five extra minutes before another offline
fight can begin; losses give no loot or experience. An unfinished cooldown and
fractional fight progress persist across claims. Short absences with no completed
fight or reward persist this progress without opening an empty report; existing
unacknowledged reports are still updated, and loss-only claims remain visible.
The existing fractional-win
save key is retained as fractional fight progress. An optional duration field
locks an unfinished fight to its original length even when live match estimates
change; new fights use the latest estimate. Legacy saves infer the duration
from their saved match estimate and still default to no cooldown. The offline
report shows seconds remaining in a partial fight when no cooldown is active.
Large absences use bounded batches whose worst-case fight and penalty times fit
the remaining budget, then individual final fights. A claim uses its starting RPG level, XP multiplier and
equipped profile, not continuously re-simulated equipment. Normal drops are
3% per ordinary victory. Each offline encounter independently has a 0.6% elite
boss or 0.06% world boss chance (mutually exclusive). Elite opponents add 0.35
log-power (2.24x stored power), world bosses add 0.75 (5.62x); both also use
RPG and stage difficulty. Victories grant exactly one Epic+ or Mythic+ drop,
respectively, with the same class power bonus and 1.5x or 3x XP. Losses grant
nothing and incur the same five-minute cooldown. All classes take the existing
fight duration. Class counts are sampled conditional on simulated wins/losses,
so the scheduler remains efficient without inventing additional encounters.
Separate class/slot/rarity groups preserve reward floors and salvage totals.
Lifetime elite/world victories and report wins/losses are persisted; legacy
boss totals remain intact and are not retroactively classified. Merged reports
with missing historical class counts label the displayed elite/world totals
as known counts rather than complete totals.
Crossing a twenty-win upgrade-drought boundary without drops guarantees one
ordinary drop. Zero wins give no new item or automated spending. The offline
pity drought carries across claims. Reports include simulated losses, total
penalty charged, time paid and any remaining cooldown; old reports do not invent losses.
Merged reports with missing historical penalty totals label the accumulated
amount as known penalty rather than a complete total. Weighted difficulty rolls
exclude zero-weight bands even at random-number interval boundaries.
Rarity counts/salvage are aggregated by slot and rarity; up to three representative
maxima per group improve affix/set selection while bounding work independently of
duration. Each multi-item maximum samples the joint distribution of victorious
difficulty and uniform random power factor using 32 bounded inverse-CDF steps.
This avoids undervaluing harder victories in long absences without adding drops
or exceeding their possible power. Small groups sample individual rolls. After 150–200 accumulated estimated
wins with no upgrade (based on actual recent win rate), one pity reward is attempted.
Earned offline pity readiness is latched before and after live win-rate updates,
so a rising target cannot revoke it. An offline equipment upgrade clears the
latch and drought together; failed attempts remain ready. The optional boolean
is persisted in existing version-2 loot saves; older saves default to unlatched
and retain their original drought and current adaptive eligibility.
Offline slot assignment uses fixed start-of-claim catch-up weights. Complement
sampling improves rare-failure accuracy for large binomial probabilities. Sparse
large batches use geometric gaps between successes rather than a Poisson
approximation, retaining the configured binomial distribution (subject to RNG
precision) with expected work proportional to rare events. Dense large
batches retain the existing normal approximation; empty
batches and unused rarity scans are skipped. Clearly outclassed groups use one
representative instead of three; zero-duration claims do not spend or grant anything. Same-second restarts and
clock rollbacks likewise leave banked materials and equipment unchanged. The lifetime salvage count
includes every rejected item in each batch.
Crafting and fusion run on the resulting materials. This is a bounded
approximation, not a frame-by-frame replay; no offline duration cap and no
offline neural matches, generations or checkpoint writes. Offline boss and pity
counts are separate from actual live victories. Reports include craft/fusion
counts, reforge totals, gross credited materials, spending, net material change, pity and power
change (a true multiplier, reciprocal for losses, or UNCHANGED). Gross totals exclude materials lost to the bank cap; older reports keep
their net totals without inventing unavailable gross numbers; incomplete totals
remain flagged when reports merge. The strongest found drop (not necessarily
equipped) is selected by raw power, then rarity on a tie; the graphical report stays open until Enter, Space or the Continue button is pressed. Training pauses while it is visible; closing the game leaves the unacknowledged report intact. Headless retains the report for the next graphical launch.

U opens/closes equipment; Tab/Left/Right switches player/opponent; Up/Down selects
a slot; C manually crafts; P cycles AUTO or explicit priorities; H opens history.
Craft buttons show the remaining material shortfall or the floating-point power
limit, preview the next Divine affix when affordable, and failed saves disable crafting and priority changes. Equipment
comparisons use reciprocal multipliers for large disadvantages and signed
percentages near unity, so tiny representable changes never display as unchanged.
Craft, fusion and reforge selection bound near-tie tolerance to 1% of the
current best efficiency (and at most 0.00000001); the reserve
label explicitly identifies when no fusion is available. Match reward
summaries always identify the outcome and include RPG progression on victories.
The equipment, history and offline report use the original converted Tekken 3 options backdrop, bitmap font sheets, blue selection bars, bevels and separate measured text cells. The live telemetry and rarity notices reuse the same bitmap theme. Original game menus, HUD and pause screens retain their own native rendering; remake-only Settings uses matching panels and English label glyphs with localized/Unicode help and editable fields kept legible. The player equipment screen marks the weakest slot with an asterisk and shows actual combat-effective HP, attack against the current opponent, armour, regeneration per second, critical hit multiplier/chance and lifesteal. Before the first fight the HP multiplier is marked as potential. An active-fight overlay shows real HP, last resolved hit (including critical markers), cumulative damage taken, actual healing and critical hits dealt for each side. The overlay hides in menus, pauses and replays. It also displays
pity progress (both win and match droughts, with READY on the next eligible victory and independent DUE labels in history), item levels, affix count, colour-coded affix segments and fusion budget status; history includes reforge,
loss streak and relief counters, and offline pity progress toward the next
eligible victory. The offline summary, equipment and history use separate fixed logical cells with measured, resolution-scaled text so long counts and power values cannot spill into adjacent cells. Manually opened
menus still pause gameplay. All live drops (including salvage) and Legendary, Mythic and Divine promotions
display a short fading/sliding notification that never pauses play.
Only one notice is retained, preferring higher rarity during a short burst.
Offline rewards retain their history and summary but never enqueue live notices.
Notice lifetimes use the event timestamp, not the next rendered frame.
Whole-log average power milestones celebrate newly crossed powers of ten once;
existing saves start at their current milestone without replaying old rewards.

## Persistence and supervision

The existing Documents/Tekken3/neat_loot_v1.json (or configured save directory)
retains its filename and version-2 schema, with optional automation counters.
New boss samples, fractional offline wins, economy, milestones, reforge counters
and live/offline drought, budget, relief and combat feedback fields default safely
when absent. No existing equipment, counters or stored brain data are reset.
Version-1 migration retains the existing .pre-rpg.bak; first upgrade of a v2
document creates .pre-auto.bak without replacing an existing backup. Existing
v2 automation saves receive a one-time .pre-reforge.bak before the new system
spends materials; no existing backup is replaced. Unknown or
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
no artificial match results or brain resets are generated. Warning and stop logs
include state/substate, phase dwell, active and paused seconds, load count, stage,
and fight health/result where available. A once-per-active-fight-second HP sample
logs a single warning after 120 unchanged samples (not proof of a stall).
Pauses do not advance active duration. A title/menu/select/continue phase that
remains unchanged for five active minutes can trigger early recovery; loading
or phase progress resets dwell, while ordinary combat retains the 20-minute
watchdog. Only bounded diagnostic state is kept. Both Arcade modes restart after abnormal runtime exits, with backoff and a stop
after five consecutive short failures or eleven automatic restarts per launcher
session. Graphical watchdog shutdown uses a nonzero exit code; unsafe persistence
uses exit 2 in both modes, stopping immediately. Normal exits stop. All refreshed runtime shortcuts hide the supervisor terminal; use the Stop Training shortcut for a graceful stop. Logs and launcher transcripts are under neat_logs (keeping only the latest log and one backup per stream). The launcher does not delete, restore or rewrite brain files.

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
The audit also checks additive/automatic reforging, adaptive pity, weighted slot
allocation, binomial symmetry, legacy and invalid reforge state, economy bounds,
boss reward scaling, damage caps, watchdog
pause/reset, milestone persistence, legacy defaults and offline gross accounting.
Budget migration, set targeting, loss relief, bounded combat adjustment and
zero-duration claim checks are included. Additional tests cover normalized rarity,
reserve bounds, health-based specialization, malformed feedback/report fields,
active fight timing, signed healing limits and bounded affix draws. Tests also
cover slot-local drop anchors, live-only drought power, biased affix count,
spending feedback migration and integer damage/healing caps.
Baseline profiles are reused during candidate scans, identical offers and unaffordable
fusion scans are skipped, history and notices are bounded,
and empty material banks skip upgrade scans. The equipment panel shows signed
percentage comparisons for close power values and remaining materials to fusion;
high-rarity notices pulse subtly. It does not construct a neural agent
or open brain files. Close other game/training instances before updating.

### Native CI and isolated Linux validation

GitHub Actions runs both smoke suites on master pushes and pull requests using
Godot 4.8 stable with a pinned archive SHA-256. The asset-free Linux helper
`bash tools/test_neat_native.sh /path/to/godot` copies tracked source into a
unique scratch project, isolates home and XDG directories, checks script errors
and requires both success markers. It never opens or copies the normal brain
or loot save directory. Windows Setup.bat continues to run both smoke tests.

On Linux, the isolated native smoke runner retains its diagnostic log directory
on failure even if NEAT_LOG_DIR was not set. Successful runs clean up only their
own temporary diagnostics; explicitly configured log directories are preserved.

Live result summaries show credited materials earned and automatic materials
spent separately (for example, MATS +1/-12), even when salvage is immediately
reinvested. Material income and spending feedback use the same actual amounts;
rewards blocked by the bank cap are not shown as credited income.
