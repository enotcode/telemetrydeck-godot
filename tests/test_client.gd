extends "res://addons/telemetrydeck/telemetry_deck.gd"
## Client with a clock that tests can move forward.

var time_offset := 0.0


func _now() -> float:
	return Time.get_unix_time_from_system() + time_offset
