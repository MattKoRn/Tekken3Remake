# NEAT revision 4: competitive evolution

Setup.bat now creates a dedicated **Tekken 3 NEAT Competitive Training** desktop shortcut alongside the existing Arcade and Headless Auto-Play shortcuts. The Documents/Tekken3 checkpoint location is unchanged. Run only one trainer at a time because the modes share this checkpoint.
Schema 2 revision 4 reads older saves, retains network weights and the frozen champion,
adds reserved temporal observation IDs, and reevaluates training genomes. Because the
two scripted attack actions are now single physical button chords, their old output
semantics intentionally change; movement macros remain compatible.

## Modes

- Arcade autoplay retains the original COM, ladder, roulette, and its adaptive difficulty.
- Headless VS training evaluates each genome with one curriculum CPU match, one current
  population peer, and one historical archive peer (a second current peer before an
  archive exists). Every opponent is frozen for that match; only the evaluated genome
  receives fitness. Peer selection is deterministic and independent of the changing live
  champion, so isolated workers use the same opponent schedule as a single worker.
- CPU win rate updates the headless curriculum at generation boundaries. CPU score
  corrections do not apply to neural opponents. The controller evaluates both sides
  through the real physical-pad simulation, with separate recurrent state.

## Evolution

Historical excess/disjoint links, enable-state divergence, nearest compatible species,
equal-fitness crossover, rare cross-species mating, recurrent mutation and dormant-edge
reactivation complement the existing innovation registry, elite preservation, adaptive
population size and stagnation recovery. Temporal observations are appended to the
220-input ABI (232 total); older 32-, 42- and 220-feature vectors still work.

Behavioral novelty includes decision mix, switching, range, spacing, defense, punish
timing, hit chains and whiffs. Archives rank novelty against generation peers as well as
historical behavior. Fitness rewards real damage, counters, dodges, blocks, punishes,
spacing and efficient hit chains; extra match shaping is bounded and damage-gated.

The combo archive records observed damaging 2–5 decision chains, not executable scripts.
The neural controller receives no scripted continuation hint. Attack outputs are single
physical pad chords; directional movement macros are retained.

## Validation

Run the existing setup smoke test, or:
```
godot --headless --path remake --script res://tests/neat_smoke.gd
```
Regression checks cover peer isolation and stability, temporal ABI, style distance,
combo bounds, curriculum boundaries and checkpoint round trips. With converted assets,
also run a short headless VS session to verify actual peer fights, then compare worker
counts using a fixed seed and fresh checkpoint. Learning effectiveness requires real
training runs; smoke checks do not establish fighting strength.
