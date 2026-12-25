extends RefCounted
## Converts running duration events to and from the form in which they are stored.
##
## A running duration is a Dictionary with [code]start[/code], [code]parameters[/code] and
## [code]include_background_time[/code].

const Ingest := preload("ingest.gd")


## [param seen_at] is the last time at which the game was known to be in the foreground.
static func to_state(durations: Dictionary, seen_at: float) -> Dictionary:
	var result := {}
	for event_name: String in durations:
		var duration: Dictionary = durations[event_name]
		var parameters := {}
		# JSON has only one kind of number, so the integers have to be listed.
		var integers := []
		for key: Variant in duration["parameters"]:
			var value: Variant = Ingest.json_value(duration["parameters"][key])
			if value == null:
				continue
			parameters[str(key)] = value
			if value is int:
				integers.append(str(key))
		result[event_name] = {
			"start": duration["start"],
			"seen_at": seen_at,
			"parameters": parameters,
			"integers": integers,
			"include_background_time": duration["include_background_time"],
		}
	return result


## The time since [code]seen_at[/code], while the game was closed, is not counted unless the
## duration includes background time.
static func from_state(stored: Variant, now: float) -> Dictionary:
	var result := {}
	if not stored is Dictionary:
		return result
	for event_name: Variant in stored:
		var entry: Variant = stored[event_name]
		if not (entry is Dictionary and entry.get("start") is float and entry.get("seen_at") is float
				and entry.get("parameters") is Dictionary and entry.get("integers") is Array
				and entry.get("include_background_time") is bool):
			continue
		var parameters: Dictionary = entry["parameters"]
		for key: Variant in entry["integers"]:
			if parameters.get(key) is float:
				parameters[key] = int(parameters[key])
		var start: float = entry["start"]
		if not entry["include_background_time"]:
			start += maxf(0.0, now - entry["seen_at"])
		result[str(event_name)] = {
			"start": start,
			"parameters": parameters,
			"include_background_time": entry["include_background_time"],
		}
	return result
