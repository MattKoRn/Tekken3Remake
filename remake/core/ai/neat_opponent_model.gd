extends RefCounted
## Controller-local causal opponent model. Only the current and past visible
## simulator observations are used. No game RNG or future commands are read.
const STATES := 27
const BUCKETS := 8
const CHANNELS := 12
var observations := PackedInt32Array()
var outcomes := PackedFloat32Array()
var transitions := PackedFloat32Array()
var state := -1
var last_bucket := -1
var last_slot := -1
var was_attacking := false

func _init() -> void:
	reset()

func reset() -> void:
	observations.resize(STATES)
	observations.fill(0)
	outcomes.resize(STATES * 4)
	outcomes.fill(0.0)
	transitions.resize(BUCKETS * BUCKETS)
	transitions.fill(0.0)
	break_sequence()

## Retain match-level habits but don't invent transitions across round breaks.
func break_sequence() -> void:
	state = -1
	last_bucket = -1
	last_slot = -1
	was_attacking = false

func observe(attacking: bool, recovering: bool, guarding: bool, slot: int, distance: float, closing: float, attack_age: int, restarted: bool = false) -> void:
	var onset := attacking and (restarted or not was_attacking or slot != last_slot)
	if state >= 0:
		observations[state] = mini(120, observations[state] + 1)
		var alpha := 1.0 / float(observations[state] + 3)
		var offset := state * 4
		outcomes[offset] = lerpf(outcomes[offset], 1.0 if onset else 0.0, alpha)
		outcomes[offset + 1] = lerpf(outcomes[offset + 1], 1.0 if recovering else 0.0, alpha)
		outcomes[offset + 2] = lerpf(outcomes[offset + 2], 1.0 if guarding else 0.0, alpha)
		outcomes[offset + 3] = lerpf(outcomes[offset + 3], clampf(closing, -1.0, 1.0), alpha)
	if onset and slot >= 0:
		var bucket := posmod(slot, BUCKETS)
		if last_bucket >= 0:
			for i in BUCKETS:
				var index := last_bucket * BUCKETS + i
				transitions[index] = lerpf(transitions[index], 1.0 if i == bucket else 0.0, 0.12)
		last_bucket = bucket
		last_slot = slot
	was_attacking = attacking
	var mode := 0 if attacking else (1 if recovering else 2)
	var distance_bin := clampi(floori(clampf(distance, 0.0, 0.999) * 3.0), 0, 2)
	var timing := 0 if attack_age < 12 else (1 if attack_age < 45 else 2)
	state = mode * 9 + distance_bin * 3 + timing

func features() -> PackedFloat32Array:
	var result := PackedFloat32Array()
	result.resize(CHANNELS)
	if state >= 0:
		var offset := state * 4
		# Scaled onset tendency, not a calibrated eight-frame probability.
		# Shrink sparse predictions toward zero until enough observations exist.
		var confidence := float(observations[state]) / float(observations[state] + 8)
		result[0] = clampf(outcomes[offset] * 8.0 * confidence, 0.0, 1.0)
		result[1] = outcomes[offset + 1]
		result[2] = outcomes[offset + 2]
		result[3] = outcomes[offset + 3]
	if last_bucket >= 0:
		for i in BUCKETS:
			result[4 + i] = transitions[last_bucket * BUCKETS + i]
	return result
