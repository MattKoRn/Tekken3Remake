# Tekken 3 NEAT (experimental, offline PlayStation Arcade and VS)

The optional NEAT mod uses the existing fight simulator. Original modes, arcade-only conversion,
netplay and the original CPU are not replaced. The mod is enabled only by explicit NEAT launch options, including the real PlayStation Arcade mode.
No game data or trained population is included.

## Windows installation

Download or clone the complete [master branch](https://github.com/MattKoRn/Tekken3Remake/tree/master),
extract it to a permanent folder, put your own PlayStation disc image under your Windows Documents folder in `Tekken3`, and double-click `Setup.bat`. The installer checks Python,
creates a local virtual environment, installs the converter dependencies, automatically installs or reuses standard Godot 4.8,
tries to install missing dependencies via Windows Package Manager (winget), and automatically searches the Windows Documents/Tekken3 folder (including subfolders and redirected Documents) for your PlayStation disc image. Any filename is accepted, with case-insensitive CUE, CHD, ISO, BIN or ECM extensions. The converter probes disc contents, not names, in that format order and continues past unrelated games, broken CUE sheets and unreadable images. It uses the first supported Tekken 3 disc (Japan Rev.1, Japan original or USA), with deterministic path ordering within each format. Keep CUE track references valid when renaming files. Unsupported or missing images produce an actionable error. FFmpeg is attempted but the converter can fall back for
uncompressed media. CHD requires chdman on PATH. Extract compressed archives first; a MAME arcade-only ZIP cannot run this PlayStation-specific mod.
Godot setup does not require winget or a manual executable path. Setup checks official releases for the newest stable 4.8 patch, reuses a compatible engine when found, or downloads the architecture-specific standard build (x64, x86 or ARM64), verifies its archive checksum and version, and stores it in `.tools/godot/`. If the release API is unavailable, it falls back to the pinned 4.8 stable release or a compatible cached installation. Existing Godot versions are not uninstalled. Python and FFmpeg may still use winget.
The installer reuses a compatible completed PlayStation conversion and current Godot import cache, or creates them when needed. It creates four desktop shortcuts for this installation:

- Tekken 3 NEAT Arcade Auto-Play: visible autonomous Arcade with random fighters and adaptive original COM.
- Tekken 3 NEAT Headless Auto-Play: the same autonomous Arcade ladder without graphics or sound presentation, running at normal 60 Hz gameplay speed (no acceleration). Use Stop Training to stop.

- Tekken 3 NEAT Competitive Training: background VS training.
- Tekken 3 NEAT Stop Training: requests a normal exit, preserving completed matches. Competitive mode finishes its current match or batch before stopping.

All runtime shortcuts launch with a hidden Windows supervisor; only graphical Arcade displays a game window. Errors use a dialog and logs. To run setup without a console, double-click `Setup.vbs`; use `Setup.bat` for visible diagnostics.

Old installer-generated shortcuts for this installation are removed. Original game, VS and champion modes remain accessible via manual launch commands.

Do not move or delete the installation folder without rerunning setup. No administrator
access is requested by the scripts themselves; package installers may prompt for elevation.
Keep your converted game assets private. Do not run multiple NEAT instances concurrently:
they share the same active checkpoint. Running Setup.bat again refreshes shortcuts without extracting the ROM or importing unchanged project inputs. The conversion manifest and required core files are checked; no ROM, Python or FFmpeg is needed again for valid converted data. Import cache metadata is checked against project inputs and the selected Godot executable; missing, changed or outdated inputs trigger a new import. The first run after an update may need a smoke test; subsequent unchanged runs reuse its successful result. The asset checks are not a byte-by-byte integrity audit. To intentionally replace the ROM conversion use `Setup.bat -ForceConvert`; to rebuild the editor import use `Setup.bat -ForceImport`; to refresh shortcuts without launching the game use `Setup.bat -NoLaunch`. It does not automatically download updates; pull master or extract a new source copy first.

## Setup troubleshooting

Setup launches the actual Godot executable directly for imports and smoke tests, using a compatibility renderer and the project working directory. Version detection, imports and headless launching use the real engine, bypassing broken Windows console wrappers (including CreateProcess error 193). The shortcuts use Windows Script Host to start a hidden PowerShell supervisor. Engine logs and launcher transcripts are retained in Documents/Tekken3/neat_logs (keeping the latest log and one backup per stream). Engine, stdout and stderr setup logs are retained in `.tools/setup-logs/` (keeping the latest run and one backup per phase); the installer prints their paths. It does not mark a failed import or smoke test as successful. Existing converted game data is retained when import fails.

## Manual launch

After the normal conversion and import:

```sh
godot --path remake -- --neat-arcade
```

### Autonomous Arcade

The NEAT network controls player 1 through the actual Arcade menu, character select and ten-stage ladder. Each new run spends five seconds moving the highlight between random unlocked fighters (all available in this isolated training session). A final uniform draw across distinct fighters avoids the last confirmed fighter when possible. Revision 8 treats the roulette fighter as provisional: once the CPU opponent is known at the VS screen, the learned fighter-selection head chooses the fighter for that match, including after wins and losses. Every loss automatically continues into character select and retries the current ladder stage up to four times. After five consecutive defeats (`MAX_CONSECUTIVE_LOSSES`), anti-stuck declines the continue (`Game Over` → `Ranking` → `Menu`) to start a fresh Arcade run from stage 1 without resetting the brain or loot progression; any victory or new run clears the consecutive defeat counter. The original ladder chooses opponents and retains its Ogre/True Ogre sequence. It skips non-combat screens where normal Start is accepted. The original memory card is not read or written; the NEAT population and curriculum are saved independently. Visible autoplay keeps simulating when its window loses focus, mutes the entire game mix until focus returns, and hides the statistics overlay by default (F3 or --stats can show it). Ordinary non-NEAT gameplay retains its existing focus behaviour.

The original COM's difficulty group (0–2) and level (0–9) are set before round initialization based on a persistent curriculum and a small later-stage bonus. The curriculum starts low, or uses a bounded estimate from an existing champion's fitness, then rises with recent wins and falls with losses. Each completed match evaluates the current genome and advances the population; no extra evaluation is counted for Ogre's transformation. Arcade and VS share the version-2 population container, now with revision-3 evolution. Scores across characters, stages and COM difficulties are not directly comparable; balanced evaluation is future work. The upgrade retains legacy node IDs, weights, historical markings and RNG; old fitness scores are invalidated once and the old champion is placed first for reevaluation. The generation counter and curriculum are retained. Close the window to stop. Do not run concurrent NEAT sessions; they share a checkpoint.

### Enhanced evolution (revision 1)

- Recurrent self/peer feedback is seeded in new genomes and structural mutations can evolve delayed links. Recurrent state and rolling observations reset at round boundaries.
- The original 32 observation channels retain their node IDs; 10 reserved channels add attack and guard trends, attack onset age, time since damage, distance acceleration, whiff/alert flags and fighter identity. Old genomes remain usable without new links.
- Fitness adds event-based whiff penalties, bounded blocking credit and penalties for distant ineffective attacks, alongside existing damage, combo, counter, dodge and win rewards.
- Adaptive mutation uses a bounded scale of 0.85–2.5. Species thresholds track a population-dependent target and distinct species elites receive reserved slots.
- A bounded diverse generation-champion archive (16 entries) and the best evaluated genome per character (up to 64 IDs) persist in checkpoints. Cross-character breeding probabilistically copies connections from these donors within the same innovation registry.
- Every fourth stagnant generation, the trainer injects fresh genomes and a mutated archive seed while preserving elite genomes. Neither recovery nor migration deletes the old population wholesale.

Character donor selection is based on observed match fitness, not a controlled benchmark. The new observation channels are causal features, not access to future opponent moves. The archive is bounded, not an unlimited historical log.

### Revision 2: repeated evaluation and behavioral evolution

Each genome now receives three completed matches before selection. Partial trial reports are saved after each match. Arcade continues its actual ladder and fighter roulette, so these are varied sequential encounters, not identical controlled repeats. Render-free VS evaluates each genome on the same three seed offsets and CPU levels 0, 2 and 4 (group 1); workers return reports in deterministic trial order, including partially evaluated genomes. The match limit counts physical matches.

Fitness averages raw match outcomes with a bounded difficulty correction. The correction uses frozen previous-generation difficulty-bucket means with shrinkage toward an explicit initial handicap; it is an estimate, not proof of fair scoring. Three bounded objectives (offense, defense and average health) add weighted credit, and separate objective elites are retained in the common population. Offensive and defensive elites sometimes cross with connection transfer. A 32-entry behavioral archive compares action-frequency distributions to the five nearest previous behaviors, adding a bounded novelty bonus. Novelty does not replace combat performance.

A character-specific library retains up to four distinct two-action follow-ups observed on consecutive decisions with actual damage in hit reaction/juggle conditions. The bank is updated only at generation boundaries and provides a small output-score hint after a confirmed hit; it never bypasses physical pad inputs or forces a combo. Timing, matchup and actual move execution can vary. Pruning applies only to offspring, removing disabled, exactly-zero and output-disconnected links while retaining innovation IDs and preserving active recurrent paths.

The checkpoint remains in the version-2 container. Revision-0/1 scores were invalidated because objectives and evaluation budget changed; existing weights, topology, archives, curriculum and generation history remain. Previously archived donor scores are reset so new evaluated scores can replace them.

### Revision 3: one fighter-aware brain

The trainer has exactly one shared evolving population, innovation registry, champion and
checkpoint, rather than loading separate networks for individual fighters. All matches contribute
to the same evolutionary process. The current genome still plays three matches even when the
Arcade roulette selects a different fighter between them. The champion is shared in play mode;
character-specific archived genomes remain breeding donors, not separate active policies.

The first 42 input channels and all previous output and hidden node IDs retain their meanings.
Two additional 89-channel blocks separately describe the controlled fighter and opponent:

- 23 one-hot character identity channels (22 known IDs plus unknown).
- 22 one-hot actual motion-bank channels (21 possible bank IDs plus unknown). Mokujin can
  therefore retain his selected identity while showing the fighting style he currently copies.
- 16 exact binary move-slot bits and 16 move-row-index bits, rather than a scalar move ID.
- 12 move traits: row availability, own-bank flag, damage, attack flag, animation length,
  first/last active frame, progress, time until active, time remaining, attack class and branch
  availability. These describe the current executing move, not future enemy commands.

There are 220 total inputs and the same 31 outputs. New genomes receive small outgoing links
from context channels up to the existing edge limit. Revision-2 checkpoints migrate in place:
existing weights and innovation IDs are retained, the old frozen champion remains intact,
and new context links are added to the training population where capacity permits. Existing
fitness and partial evaluations are invalidated once because the policies have changed;
generation history, archives, curriculum and checkpoint location remain. Legacy 32- and
42-input inference is still accepted. No separate per-character saves are created.

The architecture gives the shared brain the ability to condition decisions on the actual fighter,
opponent and move; effective character-specific strategies must still evolve through gameplay.
The physical-pad action vocabulary is unchanged. The manual headless VS trainer uses its
existing fixed roster, whereas both Arcade shortcuts continue training across random fighters.

### Headless Arcade autoplay

```sh
godot --headless --path remake --script res://app/neat_arcade_headless.gd
godot --headless --path remake --script res://app/neat_arcade_headless.gd -- --matches=10 --seed=123
```

This runs at normal speed, with a minimum 16,667 microseconds between simulation steps and no catch-up bursts. It uses the same Arcade controller and game flow, including the ladder, continues, character
selection and adaptive CPU. It uses a single sequential simulation because ladder progression and
curriculum are stateful. The separate parallel VS trainer remains available manually below.
Both Arcade modes share a checkpoint. Never run them concurrently.

### Original VS training and champion challenge

```sh
godot --path remake -- --fight --neat-train
godot --path remake -- --fight --neat
godot --path remake -- --fight --neat-train --speed=4 --quit-after-match
```

`--chars=0,1`, `--stage=0`, `--seed=123` and the fight scene's normal arguments work.
Training uses a finite 40-second round timer. Headless VS uses the same three trial seed offsets and difficulty levels for each genome within a generation. An explicit seed fixes the base across generations. Use `--neat-fresh`
to ignore checkpoints and disable saves for an experimental session. F3 toggles the status.
Rendered training is still available. For render-free training, run:

```sh
godot --headless --path remake --script res://app/neat_headless.gd -- --workers=1
godot --headless --path remake --script res://app/neat_headless.gd -- --workers=4 --matches=100 --seed=123
```

The headless trainer runs the real VS simulator without a view or audio director, at normal 60 Hz per match, using default
characters, costumes, stage, two-round wins and a 40-second timer. Workers (1–8, bounded by
logical CPU count) are isolated processes evaluating distinct trials from one generation.
The coordinator applies reports in genome/trial order and alone writes the checkpoint.
Parallel batches are discarded on worker failure or timeout; interrupted serial matches
or uncommitted batches are repeated. Optional parallel VS workers improve aggregate throughput by playing independent matches simultaneously, but each match runs at normal speed.
`--matches=N` stops after N completed matches; zero runs continuously. `--neat-fresh` disables
checkpoint reads/writes. Do not start a second coordinator, rendered training or Arcade concurrently.

## Evolution and scoring

24–64 genomes per generation, 220 normalized/discrete observations, 30 physical-pad actions and one
phase-duration output. The network evolves feed-forward and recurrent connections, including
self-loops; backward/same-rank connections use the previous decision's activation. Memory is
per controller and resets on each round/match. Historical markings, crossover, fitness sharing,
species and an elite remain. After four stagnant generations the population grows by eight
(up to 64); improvements shrink it toward 24. Mutation strength increases with stagnation
(up to 2.5x), and compatibility threshold tracks a target of 4–8 species.

Inputs include health, spacing, movement, attack/pending states, guard, recovery, animation
timing, relative angle, timer, previous decision and recent damage. Actions use actual physical
pad words, including directional attacks, simultaneous buttons, dashes, backdashes and timed
multi-press sequences. The duration output chooses 2–8 frames per phase in training.
These sequences are not guaranteed character-specific moves; the simulation decides what executes.

Fitness uses actual normalized damage (+100 dealt, -75 taken per full bar), match and round
outcomes, damage-linked counter-hit, recovery/whiff punishment and follow-up bonuses,
plus small guard/nearby whiff-avoidance rewards and idle/repeated attack penalties.
The latter are behavioral proxies, not a verified combo or dodge classifier. Three matches per genome reduce single-match noise, but Arcade scores across different opponents/settings can still be noisy.

Adaptive play does not evolve or change the champion. A smoothed player win estimate adjusts
the reaction interval (2–12 frames) and random action probability (2–40%) between completed
matches, with a bounded adjustment. Before training produces a champion, an unevaluated
initial genome is used instead. This does not guarantee a strong or balanced opponent.

## Persistent memory

Before revision 7, the versioned, object-free Godot binary checkpoint `Documents/Tekken3/neat_population_v2.dat`
contained population, innovations, topology ranks, champion, generation, cursor, RNG and
adaptive difficulty. Its backup and temporary write file are in the same folder. Setup passes
the Windows known Documents path (including redirected Documents); direct launches use the OS
Documents directory. Parallel VS job snapshots and results are also stored there.

On first persistent launch, legacy checkpoints (both v1 and v2, primary and backup) are copied
from the old Godot user data directory if no corresponding Documents checkpoint exists.
Existing Documents saves are never overwritten by migration. Originals are retained for safety;
a migration marker prevents old saves from being resurrected after an intentional reset.
Version 1 is archived only and is not compatible with version 2. Do not remove any checkpoint during an upgrade. Revision 7 reads the old checkpoint without replacing it; see the revision-7 section below.
A closed or reset unfinished match is evaluated again from its beginning.

## Validation

With Godot 4.8 installed and scripts imported:

```sh
godot --headless --path remake --script res://tests/neat_smoke.gd
godot --path remake -- --fight --neat-train --quit-after-match --speed=4
godot --path remake -- --fight --neat
```

Strict Variant conversion helpers keep the project's warnings-as-errors enabled. The standalone smoke test checks numeric conversion, malformed checkpoints, seeded inference, recurrent feedback/reset, adaptive population growth, topology evolution, champion retention,
bounded outputs, checkpoint serialization, invalid-state rejection, deterministic resume, partial trials, objective fitness, difficulty correction, combo retention, novelty and recurrent-safe pruning.
Manual checks: verify three completed matches advance the genome, restart after one or two and verify partial persistence,
play matches and check difficulty changes, then launch the original game and confirm its normal
modes still work. Run the existing quick tests for regression coverage.

## Revision 5: adaptive neural dynamics

The competitive trainer retains CPU, frozen current-peer and historical-peer trials. Current-peer selection uses a common generation anchor except when evaluating the anchor itself; character pairings rotate across generations in the existing ten-fighter benchmark roster. The Arcade ladder and roulette remain uncontrolled, and scores across modes are still estimates, not a fully balanced tournament. A bounded worst-trial penalty favors robustness. Fitness also includes a small damage-per-attack bonus and a penalty for passive defense while losing the damage exchange.

The append-only observation ABI now has 240 inputs (32/42/220/232 still accepted). Eight causal features track repeated enemy attack slots, move switching, approach/retreat velocity, crouching, whiffs, recovery and attack interval. No future input is exposed. Two optional inherited genome traits evolve bounded signed Hebbian plasticity and evidence-gated hidden-node retention. Plastic traces decay and stay within ±0.5; inherited weights never change during play. Each controller has independent traces and activations, reset at round boundaries. Legacy policies default to zero for both traits. Crossover blends these traits and compatibility distance includes them. Revision-4 checkpoints migrate in place with reevaluation, preserving the existing frozen champion and innovation registry.

Offspring-only complexity management gradually removes weak redundant links under a soft edge budget that expands during stagnation. The hard edge limit stays 384. Additional style elites are selected from the stronger half of the generation for aggression, counter-defense and evasive spacing; they remain part of one shared population. Low-diversity stagnant populations can trigger recovery earlier. Existing Windows setup and shortcuts remain unchanged.

Run `godot --headless --path remake --script res://tests/neat_smoke.gd` for added plasticity, gated memory, checkpoint bounds and compatibility tests. Runtime performance and learning strength require real training runs; the revision does not claim improved win rates without measurement.

## Revision 6: adaptive neural genes and competitive niches

Connections may carry individual signed learning rates (±0.08); four-field legacy edges retain the genome-wide fallback. Hidden and output neurons evolve tanh, softsign, clipped-linear or sine activation, bias and response; hidden modulators evolve signed control over a bounded next-decision learning gate. Crossover inherits neuron genes and rates. Local Hebbian learning combines with reward-modulated eligibility from previous decisions. Actual damage, whiffs, blocks and evasion provide bounded causal feedback. Reward-enabled policies retain half their temporary traces into the next round after applying its preceding outcome; activations reset each round and all learning state resets each match. Final match outcomes affect fitness and rating, not subsequent-match weights. Evolved tempo expands training phases to 1–12 frames; legacy tempo stays 2–8.

The persistent 4×4×4 MAP-Elites archive retains the best observed fitness in aggression/defense/range cells and contributes additional breeding donors. Fitness across Arcade and VS is not strictly comparable. Peer reports carry frozen opponent ratings; the evaluated genome receives a one-sided Elo update (K=24, initial 1000), committed at generation end. Offspring ratings regress toward 1000. This is an approximate indicator rather than reciprocal tournament Elo. CPU matches do not update ratings.

Headless VS schedules 21 VS character IDs (0–20; excludes Tekken Force-only enemies), rotates controlled sides and enables Mokujin's available style pool. Every genome receives the same three ordered character pairs per generation. All 420 ordered non-mirror pairs appear in 140 generations, with the checkpoint seed determining the starting offset; the next cycle reverses sides. This is population-wide coverage, not 420 matches per individual. The initial Arcade roulette is provisional under Revision 8; see the fighter-selection section below. Revision 5 saves retain the frozen champion and inherited weights; training genomes are reevaluated with the new reward trait. The 240-input/31-output ABI and setup shortcuts remain unchanged.

Added smoke checks cover signed reward plasticity, isolation, modulation, tempo, Elo, MAP checkpoint persistence, schedule coverage and invalid learning rates. Actual match simulation and learning effectiveness require Godot and converted assets.

## Revision 7: predictive, modular and self-adapting evolution

Revision 7 adds twelve causal opponent-model channels after the original 240, for 252
controller inputs and the unchanged 31 outputs. Existing 32/42/220/232/240-input
networks remain valid, and the previous input IDs and meanings do not change.
Each controller estimates next-frame attack-onset tendency, recovery and guarding,
signed closing motion, and eight hashed next-attack-slot transition tendencies from
observed state, distance and attack age. The estimates are bounded heuristics, not
calibrated probabilities or access to future commands. The model survives rounds
but breaks its transition sequence at round boundaries; it resets for each match.

Training offspring can acquire new predictive links, three independently inherited
mutation multipliers (0.25–3x), and optional seven-field neuron genes. The new neuron
fields encode slow retention (0–0.995), hidden module membership (-1 or one of five
groups), and signed attention (-1 to +1). Modules aggregate previous hidden
activations and send bounded learned signals to movement, defense, attacks,
combination-action and tactical/tempo outputs; this is a modular recurrent graph,
not five independently trained policies. Attention scales sensory edges using
current observations and previous module activations. Slow traces survive round
boundaries and reset per match. All of these features default to the old behavior
for legacy policies. Existing recurrent activation and temporary plasticity
continue to be controller-local; inherited weights do not change during inference.

Competitive VS retains its three-trial budget and generation-frozen peers. It
alternates historical champions with MAP-Elites behavioral rivals, periodically
selects a high-rated exemplar, and prefers empirically difficult measured niches
when sufficient data exists. Bounded matchup and rival-niche win histories are
saved, with frozen references used by workers. Every fourth generation's CPU trial
may revisit a weak observed non-mirror matchup; the other trials use the original
rotating schedule. The baseline full-roster schedule remains available, but the
targeted substitutions mean exact 420-pair coverage per 140 generations is no
longer guaranteed. Arcade roulette is unchanged. This curriculum does not create
custom mid-fight save states or guarantee balanced cross-mode comparisons.

Selection uses nondominated fronts across damage, defense, punishment, successful
combo frequency, worst-trial outcome (robustness proxy), and win rate. Species
parent pools, crossover priority and reproductive weights use front rank, with
scalar score as a secondary signal. The scalar champion is still retained; older
incomplete generations lacking the new metrics fall back to scalar selection.
The connection budget starts at 384 and can grow by 64, up to 768, at four-generation
intervals when the best score improves and the best graph uses at least 85% of
capacity. Expansion is not guaranteed. Soft offspring compaction and a bounded
complexity cost discourage unnecessary connections; the enlarged cap can increase
simulation CPU/memory costs and checkpoint size.

### Brain preservation and Windows setup

The active revision-7 checkpoint is **Documents/Tekken3/neat_population_v7.dat**
(still schema 2 internally). On the first compatible launch the old v2 primary,
backup or pending file is read without modifying it, then future completed-match
saves use the new filename. Revision-6 populations resume with their generation,
cursor, partial reports, RNG, historical markings, weights, champions and archives
intact. New genes are introduced through ordinary breeding, not forced migration.
Older revisions retain the earlier compatibility migration behavior in memory
(including reevaluation); all original files remain untouched. Invalid or
unsupported old data disables saving instead of initializing over it. If an
existing active revision-7 file cannot load, recovery from its backup/pending copy
is read-only and automatic saving is disabled until the user resolves the files.
Normal healthy revision-7 saves update that new active checkpoint and its backup.
Keep all legacy and current files when updating. Do not run multiple writers.

The existing Setup.bat, Setup.vbs and desktop shortcuts remain the entry points;
no additional installation is required. Stop training before pulling master and
rerun Setup.bat to refresh the import/smoke-test cache. The smoke suite includes
predictive ABI, causal model isolation, memory and module behavior, attention,
mutation inheritance, Pareto fronts, frozen curriculum, budget validation, revision-6
resume and byte-for-byte legacy checkpoint preservation using isolated fixtures.
Real match simulations and learning-strength benchmarks are still required to
establish performance improvements.

## Revision 8: lifelong opponent-aware fighter selection

Visible and headless offline Arcade now use the same learned fighter-selection
head. The initial five-second character roulette is only provisional because the
original game creates the opponent ladder after character select. The trainer
chooses the actual fighter once the opponent is known, before the VS portraits
and fighters load. This applies to every stage and every retry. The original
ladder order, CPU character, boss transformation and match progression remain
intact. A mirror match changes only the learner's costume if necessary. The
available candidates come from the real unlocked character-select grid.

The selection head is a sparse online logistic neural unit with learned global,
fighter, fighter/opponent pair, difficulty and fighter/difficulty weights. It is
separate from, and shares persistence with, the existing evolving combat policy.
The decision favors the highest predicted match outcome 80% of the time; 12%
uniform exploration and 8% uncertainty-directed exploration remain active for
the lifetime of training. Old Revision 7 matchup outcomes supply a weak prior,
with decreasing influence as the new head gathers its own experience. Wins,
draws and losses update the head after completed Arcade matches only; abandoned
matches do not count. Ogre's two forms in one match are attributed to the
opponent shown at the start of that match.

The learning rate does not decay to zero and selection has no generation or
match-count stopping condition. The bounded effective counts and weights
permit adaptation when the shared combat brain changes. Predictions are
estimates of observed outcomes rather than guarantees, and changing loot,
difficulty and combat genomes can confound them. The competitive VS benchmark
schedule remains unchanged.

The new writable checkpoint is **neat_population_v8.dat** in the existing save
directory. It stores the complete combat brain, selection weights, effective
counts and the existing RNG state. First launch imports a valid v7 checkpoint
read-only, falling back to v2 only if no v7 checkpoint files exist. Unreadable
newer files stop persistent training rather than silently restarting from an
older generation. All pre-upgrade checkpoint files, including backups, remain
untouched. The existing Setup.bat and shortcuts work without a new installer.

Smoke tests cover distinct enemy counters, continuous exploration, learning
reversal after sample-count saturation, invalid weight rejection, persistence,
and byte-for-byte preservation of the previous checkpoint.


### Revision 9: stability, balance and checkpoint protection

The writable checkpoint is now `neat_population_v9.dat`. Revision 8, revision 7 and legacy
checkpoint files are imported read-only, retaining the existing population, champion,
generation, pending trials, innovation registry and fighter selector when present.
Before each subsequent save, the serialized pending checkpoint is validated, and the
previous active file is copied to a unique `.backup-<timestamp>-<pid>-<ticks>` archive
and SHA-256 checked. Existing archives are never rotated or deleted by the trainer.
A failed write, unreadable active checkpoint or existing pending file is preserved.
If a backup is recovered, training persistence is disabled until the user reviews
the files manually. Do not run multiple trainers against the same directory.

These archives can consume substantial disk space during unattended training.
Move reviewed archives to a separate safe location if necessary; never delete the
only known-good checkpoint. The trainer does not automatically prune them.

Damage and win rewards remain unchanged. Repeated-action counter, punish and combo
bonuses diminish after two repeats, match defense credit is capped at 8 and approach
credit at 4. Unproductive inactivity while free to act incurs a capped 12-point
penalty after a 120-frame allowance; forced recovery, hit reactions and imminent
attacks are excluded. Existing evaluations are retained, so fitness comparisons
across the transition are approximate. No win-rate improvement is asserted.

Offspring mutation rate, growth and weight perturbation are bounded to limit
destructive high-stagnation changes; champions and existing weights are retained.
Node collection uses set-style membership, Pareto fronts compare each pair once,
and headless VS reuses its input buffer. Simulation remains at normal 60 Hz speed.
A held face button release no longer clears a newly pressed independent button.

Setup.bat still installs dependencies and creates the existing desktop shortcuts;
all smoke-test phases now time out rather than hanging indefinitely and parse
errors with a zero process exit code receive explicit diagnostics. The NEAT
smoke suite includes archive integrity, pending-file protection, read-only
recovery, capped passive penalties and tied Pareto fronts. Run `Setup.bat -NoLaunch`
after updating to validate imports and both smoke suites without starting training.


### Revision 10: checkpoint compression and combat attribution

The current writable checkpoint is `neat_population_v10.dat`. All earlier files, including
v9 backups, remain untouched. New files store a format marker, bounded expanded byte count
and Zstandard-compressed serialized Variant (no objects). The decoder accepts historical
uncompressed checkpoints, rejects truncated or oversized input, and still validates the
restored population and fighter selector before replacing any active checkpoint. Existing
migration staging files are never reused; backup copies are checked with SHA-256. Recovery
from a pending or archived prior checkpoint is read-only until manually reviewed. Compression
reduces future backup size but backups still accumulate and are never automatically pruned.

Fitness no longer pays the approach bonus for a zero-damage match. Defense and health
objectives are scaled by damage dealt per round, with a 35% floor, so passive specialists
cannot receive full objective credit merely by running out the timer. Block bonuses require
a nearby attack; a dodge proxy also requires observed distance change. Range penalties apply
to actual whiffs from attacks that began outside 2000 distance units (0.15 each, capped at 6),
not to every held input or to successful long-range attacks. These are heuristic distances,
not exact per-character reach data.

The controller associates combo rewards with observed attack starts and changes of move slot.
A follow-up requires prior reaction or airborne state, a distinct attack, clean damage and
the existing time window. Blocked hits and taking damage break chains. Multi-hit damage from
a single attack does not grant separate combo bonuses. Delayed hits still use the observed
starting action rather than a later policy choice. This attribution is conservative, not a
frame-perfect attack identity tracker. Paused or frozen frames emit neutral and preserve
macro timing; the held-button release helper retains newly pressed independent buttons.

Species reproduction uses normalized square-root fitness with a minimum weight. Elite
selection rotates when species outnumber slots, and stagnant generations broaden the parent
pool and preferentially revive the most genetically distinct archived policy as a mutated copy.
Existing brain contents and historical evaluation scores are retained; new fitness scores are
not strictly comparable with old scores.

The Windows installer now diagnoses up to four failing dependencies on either import or smoke
test parser failure. The native script uses isolated test directories, excludes population
files, and supports NEAT_LOG_DIR for retained logs. GitHub Actions attempts to upload these
diagnostics even on failure. Synthetic regression cases cover the compressed format, combo
causality, long-range whiffs, input edges and passive objectives. Run Setup.bat -NoLaunch to
validate locally before launching training. No successful native Godot run or actual gameplay
benchmark is implied by this change.


### Revision 11: checkpoint integrity and conservative training balance

The new writable checkpoint is `neat_population_v11.dat`. The v11 envelope uses a
distinct magic, expanded-byte count and SHA-256 of the Zstandard payload. A mismatch is
rejected before decompression; decoded state is still shape-validated. The v10 compressed
and legacy uncompressed decoders remain supported. All v10 and older files and archives
are retained, and recovery from pending or archived data remains read-only. The checksum
detects accidental corruption, not deliberate modification by a party who can rewrite the
checksum. Synthetic tests cover a valid compressed v10 import, truncated headers, truncated
payloads, bit flips, excessive expanded size, read-only backup recovery and unchanged
fixture bytes. No actual training brain is used in those tests.

Fitness correction now includes a bounded, shrunk estimate from frozen matchup history
(up to 12 points) for CPU trials and frozen peer Elo (up to 15 points) for self-play.
Existing matchup history may mix CPU and peer observations; these corrections are heuristic,
not a controlled estimate of fighter or difficulty advantage. Every fourth generation has
two CPU trials instead of one. Earlier fitness values, pending reports and champion weights
are preserved; cross-version fitness comparisons are therefore approximate.

Range shaping learns a bounded, match-local maximum successful startup distance for the
actual motion bank and move slot; at least two distinct clean attacks are required before
using the estimate. Unknown attacks retain the 2000-unit fallback; learned reach includes
a 400-unit margin. This is empirical startup reach, not a full hitbox calculation, and is not
persisted. Punish credit requires the attack to start and hit during observed enemy recovery
or whiff vulnerability, with no simultaneous damage and at most one reward per attack.
Late inactivity while trailing in a timed round incurs up to 8 additional points after
60 qualifying frames; leading and infinite-time situations avoid that additional penalty.
A pre-step observation is consumed once to avoid duplicate damage rewards.

Offspring weight perturbations are capped at 0.75 per incremental mutation; maximum
weight-change and toggle probabilities are reduced. The inference loop reuses computed
plastic-edge input values, while validation probes no longer seed a random population
before restoring a checkpoint. These reduce redundant work, but no runtime benchmark
has been performed. Windows setup writes cache keys via temporary files and records an
in-progress marker before import, so a partially completed import cannot be adopted as
current on retry. The marker is removed only after a successful import and key write.
ROM data and brain files are not removed.

Native smoke verification remains blocked if CI logs are unavailable. The added regression
cases must be run in Godot; run `Setup.bat -NoLaunch` locally before starting training.


### Revision 11 maintenance: recovery, causal observations and diagnostics

No checkpoint format change is required. Existing v11 active checkpoints remain in place
and every normal save archives and SHA-256 verifies the previous active contents before
replacement. After the new active checkpoint is renamed into place, older v11 backups
beyond the single most recent backup are pruned (pre-upgrade legacy brain revisions remain
untouched). If both active and pending files decode, a pending checkpoint is selected
read-only when its generation, genome cursor, pending trial count and Arcade match count
are at least as advanced (in that priority order). Both files remain untouched. Older or
invalid pending data does not supersede valid active progress. Invalid scalar metadata
is rejected before restoring the engine. Competitive training stops on unsafe persistence
at startup or after a report, rather than continuing unsaved. No automatic promotion or
reset occurs, and backups are never pruned when a save fails.

Training shaping removes survival bonuses for zero-damage matches and caps penalties
for retreat while free to act and not leading. A new move-frame cycle identifies same-slot
attack restarts. Recovered opponents and simultaneous damage terminate combo chains;
match completion is deduplicated. Predictor onset estimates are shrunk for sparse
observations without changing input channel count. Difficulty uses a five-percentage-point
deadband and smaller bounded steps. Global champions receive an exact, independent elite
copy when their inherited policy differs from the generation elite, rather than relying
on an approximate genetic-distance threshold. Existing scores remain unchanged.

Competitive headless training accepts `--neat-profile` after the Godot `--` separator.
It reports measured neural inference milliseconds per decision and checkpoint milliseconds
per completed report; profiling uses one worker for attribution. Peer and worker
initialization skips unused random population seeding. This instrumentation is opt-in,
not a measured performance improvement. Launcher parse errors stop automatic restart,
and setup verifies saved shortcut targets and arguments before launch.

Regression fixtures use isolated synthetic data, never the user's brain files.
Native Godot compilation and Windows installer execution still require actual runtime
validation. Run `Setup.bat -NoLaunch` and inspect the original Godot diagnostic log
if it fails.


### Revision 11 maintenance: recovery inspection and combat/evolution polish

No checkpoint version bump. Setup adds **Tekken 3 NEAT Checkpoint Recovery** to the
desktop. It opens a read-only report identifying the selected compatible checkpoint,
generation, cursor, pending trials, Arcade matches and up to 12 recent filenames.
It never migrates, promotes, edits or removes a checkpoint. Other files are listed,
not individually validated. Launchers validate installation stamps, changed scripts
and the converted manifest, then run the read-only preflight under the existing
exclusive session lock. A blocked preflight prevents training. Unrecognized
checkpoint revisions and interrupted migration staging files fail closed rather
than starting a fresh population. Existing files require manual review in that case.

Counter-hit shaping is paid once per observed attack and excludes guarded hits and
trades. Confirmed defensive openings can yield a capped follow-up bonus within
24 frames (maximum 6 points per match). Actual repeated move identity is the
motion bank plus move slot, independent of neural input choice; empty repeated
attack penalties apply per whiff, not per held frame. Raw damage rewards remain.
Combo records preserve the highest observed damage and add optional bounded
sample/mean metadata; ranking uses both peak and mean. Evidence counts are
aggregated observations, not a calibrated combo success rate. Old combo records
without metadata remain valid. The existing four-entry archive limit remains.

Each generation with space receives one gently perturbed champion descendant
(up to four enabled weight changes, each at most 0.2), preserving the parent and
ordinary elite policies. Difficulty cannot rise after a loss or fall after a win
merely because its moving average lags. Draws do not change it. Sparse CPU
generation samples produce smaller curriculum adjustments. Inference sorts only
computational nodes rather than input nodes already populated. No measured
speedup or win-rate claim is made.

An append-only five-output locomotion head (`EXTRA_OUTPUT_BASE`, preserving existing
31-output checkpoints and hidden node IDs) lets the neural network explicitly gate and
control walking (`FWD`/`BACK`), full ducking (`DOWN`, `d/b` crouch guard, `d/f` crouch
forward), jumping (`UP`, `u/f` forward jump/hop, `u/b` back jump/hop), and quick
sidesteps without being drowned out by the 22 attack outputs. Base directional actions
also enforce Tekken 3's hold thresholds (at least 10 frames to walk, 12 frames for bare
`DOWN` to enter full crouch, and 11 frames for bare `UP` to launch a jump rather than
sidestepping), and ducking under or jumping over nearby whiffed attacks receives the
same bounded evasion credit as stepping out of range. Existing checkpoints load intact
and offspring automatically seed links into the locomotion outputs during evolution.

### Per-fighter brains

Each fighter now trains and persists its own separate NEAT brain under
`Documents/Tekken3/brains/neat_brain_<id>_<name>_v11.dat` (keeping only the latest file
and one SHA-256-verified backup per fighter). New fighters start fresh at generation 0
with the five-output locomotion head wired immediately; any existing shared
`neat_population_v11.dat` remains untouched as an archive. Shared Arcade matchup
selection and curriculum metadata persist separately in
`Documents/Tekken3/brains/neat_selector_v1.dat` (also keeping one backup). Arcade
Auto-Play (visible and headless), rendered VS (`--fight --neat` / `--neat-train`), and
Competitive Headless VS (`--char=<id>` or automatic rotation across fighters, sparring
against rival fighters' champions when available) all automatically load and save the
active fighter's dedicated brain. `neat_checkpoint_health.gd` inspects both the legacy
shared checkpoint and all per-fighter brains read-only.

Run Setup.bat -NoLaunch after pulling. CI compilation remains unverified where
logs are unavailable; new native test cases cover recovery entry compilation,
move identity, combo statistics, difficulty direction, gentle offspring and
inference ordering.
