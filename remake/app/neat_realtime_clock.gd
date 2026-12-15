extends RefCounted
## Real-time 60 Hz simulation pacing, independent of rendering and wall-clock
## adjustments. A slow machine runs slower rather than catching up in bursts.
const FRAME_USEC := 16667
var last_step_usec := -1

static func remaining_usec(previous: int, now: int) -> int:
	return 0 if previous < 0 else maxi(0, previous + FRAME_USEC - now)

func wait_for_step() -> void:
	var now := Time.get_ticks_usec()
	var remaining := remaining_usec(last_step_usec, now)
	while remaining > 0:
		OS.delay_usec(remaining)
		now = Time.get_ticks_usec()
		remaining = remaining_usec(last_step_usec, now)
	last_step_usec = now
