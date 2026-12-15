extends RefCounted
## Stable fighter/move observations for the single shared NEAT policy.
## Never encode object IDs, future input, pending enemy commands, or hidden RNG.
const Population = preload("res://core/ai/neat_population.gd")

static func _one_hot(out: PackedFloat32Array, offset: int, value: int, count: int) -> void:
	var index := value if value >= 0 and value < count - 1 else count - 1
	out[offset + index] = 1.0

static func _bits(out: PackedFloat32Array, offset: int, value: int, count: int) -> void:
	for bit in count:
		out[offset + bit] = 1.0 if (value & (1 << bit)) != 0 else 0.0

static func encode(fighter: FighterState) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(Population.CONTEXT_PER_FIGHTER)
	var offset := 0
	_one_hot(out, offset, fighter.char_id, Population.CONTEXT_CHARACTER_COUNT)
	offset += Population.CONTEXT_CHARACTER_COUNT
	# Mokujin's bank changes each round, while the selected identity stays 15.
	_one_hot(out, offset, fighter.bank_type, Population.CONTEXT_BANK_COUNT)
	offset += Population.CONTEXT_BANK_COUNT
	_bits(out, offset, fighter.cur_slot, Population.CONTEXT_SLOT_BITS)
	offset += Population.CONTEXT_SLOT_BITS
	var row: MoveRow = fighter.root_move if fighter.root_move != null else fighter.move
	if row == null:
		return out
	_bits(out, offset, row.index, Population.CONTEXT_ROW_BITS)
	offset += Population.CONTEXT_ROW_BITS
	# Move slots and row indices are discrete, not an ordinal skill scale.
	# Numeric properties describe the currently executing move.
	var frame := float(maxi(0, fighter.move_frame))
	var duration := float(maxi(1, row.length))
	out[offset] = 1.0
	out[offset + 1] = 1.0 if row.bank != null and row.bank == fighter.bank else 0.0
	out[offset + 2] = clampf(float(row.damage()) / 100.0, 0.0, 1.0)
	out[offset + 3] = 1.0 if row.attack != 0 else 0.0
	out[offset + 4] = clampf(duration / 120.0, 0.0, 1.0)
	out[offset + 5] = clampf(float(row.active_first) / 120.0, 0.0, 1.0)
	out[offset + 6] = clampf(float(row.active_last) / 120.0, 0.0, 1.0)
	out[offset + 7] = clampf(frame / duration, 0.0, 1.0)
	out[offset + 8] = clampf((float(row.active_first) - frame) / 60.0, 0.0, 1.0)
	out[offset + 9] = clampf((duration - frame) / 120.0, 0.0, 1.0)
	out[offset + 10] = clampf(float(row.attack_class()) / 3.0, 0.0, 1.0)
	out[offset + 11] = 1.0 if row.branches >= 0 and row.branches != MoveRow.NO_LIST else 0.0
	return out

static func append_to(base: PackedFloat32Array, own: FighterState, enemy: FighterState, history: PackedFloat32Array = PackedFloat32Array()) -> PackedFloat32Array:
	var result := base.duplicate()
	result.append_array(encode(own))
	result.append_array(encode(enemy))
	for i in Population.HISTORY_INPUTS:
		result.append(history[i] if i < history.size() else 0.0)
	return result
