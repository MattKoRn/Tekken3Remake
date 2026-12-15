# NEAT Arcade loot and offline rewards

Launch using the existing NEAT Arcade shortcut. U opens/closes the global equipment screen; Tab or Left/Right switches to the current opponent profile; P cycles the preferred stat (or overall power). The offline report requires Enter, Space or a click on Continue. The fight is paused while either screen is open. Headless sessions log the report and preserve it for the next graphical launch.

All eight slots are shared by the AI's fighters. Best item per slot is equipped automatically; lower or equal scored rolls are discarded. Each item has a stat affinity; a selected affinity receives a 15% score preference during automatic comparisons. The opponent's temporary equipment is rolled at each match, usually 75–125% of the arithmetic mean of player gear, with a 5% elite chance (150–250%). A live AI victory has independent 12% normal loot and 2% opponent equipment steal rolls. Offline victories are estimates derived from previous performance at 25% efficiency; their loot chance is 0.5%. No neural matches, generations or brain saves are simulated offline. Long absences are processed in aggregate; only the best candidate in each slot is retained.

Gear multipliers use base-10 logarithms rather than overflowing the original game's fixed-point health values. There is no fixed item/stat tier cap; the representation is ultimately limited by floating-point precision. Health/defence are effective health, attack modifies damage, regeneration heals during combat, and critical power applies on deterministic critical hits. The engine's normal fixed-point health bar and KO rules remain intact. The original game modes and original memory cards are not changed.

The separate save file is `Documents/Tekken3/neat_loot_v1.json` (or the existing configured NEAT save directory). It contains gear, XP, counters, timestamps and the pending offline result. It is not a neural checkpoint. Use one persistent instance at a time, as the original NEAT save system also expects. The existing Setup.bat and shortcut continue to work. `--neat-fresh` does not read or write loot saves.

Smoke test (from repository root, with Godot available and the project imported):
```
godot --headless --path remake --script res://tests/neat_loot_smoke.gd
```
The test does not construct a neural agent or access any brain files. Windows Setup runs it automatically alongside the existing NEAT smoke test before creating shortcuts.
