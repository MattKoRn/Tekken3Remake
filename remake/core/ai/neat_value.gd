extends RefCounted
## Narrow Variant values before numeric conversion in strict GDScript.
static func integer(value: Variant, fallback: int = 0) -> int:
	if value is int:
		var result: int = value
		return result
	if value is float:
		var number_value: float = value
		if is_finite(number_value) and absf(number_value) < 9.22e18:
			return int(number_value)
	return fallback

static func number(value: Variant, fallback: float = 0.0) -> float:
	if value is float:
		var result: float = value
		return result
	if value is int:
		var integer_value: int = value
		return float(integer_value)
	return fallback

static func flag(value: Variant) -> bool:
	if value is bool:
		var result: bool = value
		return result
	return false
