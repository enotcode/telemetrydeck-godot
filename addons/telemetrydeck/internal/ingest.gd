extends RefCounted
## Builds events in the format of the TelemetryDeck ingest API v3.
##
## The server rejects a whole batch if a single event in it is invalid, so everything
## that could make an event invalid is cleaned up here.
## See https://docs.telemetrydeck.com/ingest/v3/

const MAX_EVENT_BYTES := 1_000_000


static func is_valid_identifier(text: String) -> bool:
	return not text.is_empty() and sanitize_identifier(text) == text


## Replaces everything except ASCII letters, digits, '.', '_' and '-' with '_'.
static func sanitize_identifier(text: String) -> String:
	var result := ""
	for i in text.length():
		var c := text.unicode_at(i)
		var allowed := (
			(c >= 65 and c <= 90) or (c >= 97 and c <= 122) or (c >= 48 and c <= 57)
			or c == 46 or c == 95 or c == 45
		)
		result += text[i] if allowed else "_"
	return result


## Same as the other TelemetryDeck SDKs, so the same user is recognized across platforms.
static func hash_user(user: String, salt: String) -> String:
	return (user + salt).sha256_text()


static func iso8601(unix_time: float) -> String:
	var milliseconds := roundi(unix_time * 1000.0)
	@warning_ignore("integer_division")
	var text := Time.get_datetime_string_from_unix_time(milliseconds / 1000)
	return "%s.%03dZ" % [text, milliseconds % 1000]


static func uuid_v4() -> String:
	var bytes := Crypto.new().generate_random_bytes(16)
	bytes[6] = (bytes[6] & 0x0f) | 0x40
	bytes[8] = (bytes[8] & 0x3f) | 0x80
	var hex := bytes.hex_encode().to_upper()
	return "-".join([hex.substr(0, 8), hex.substr(8, 4), hex.substr(12, 4), hex.substr(16, 4), hex.substr(20)])


## Returns a value that can be sent as JSON, or null if the parameter has to be skipped.
static func json_value(value: Variant) -> Variant:
	match typeof(value):
		TYPE_BOOL, TYPE_INT:
			return value
		TYPE_FLOAT:
			return value if is_finite(value) else null
		TYPE_NIL, TYPE_OBJECT, TYPE_CALLABLE, TYPE_SIGNAL, TYPE_RID:
			return null
		_:
			return _clean_text(str(value))


## Returns the event as one line of JSON, or an empty string if it is too large to be accepted.
static func encode(core: Dictionary, parameters: Dictionary) -> String:
	var fields := {}
	var rewritten := {}
	for key: Variant in parameters:
		var value: Variant = json_value(parameters[key])
		var name := str(key)
		if value == null or name.is_empty():
			continue
		if is_valid_identifier(name):
			fields[name] = value
		else:
			rewritten[sanitize_identifier(name)] = value
	# A key that was valid to begin with wins over a rewritten one.
	fields.merge(rewritten)
	# Only event() can set the float value: the server expects a number here.
	fields.erase("floatValue")
	fields.merge(core, true)

	var line := JSON.stringify(fields)
	return line if line.to_utf8_buffer().size() <= MAX_EVENT_BYTES else ""


## Like JSON.parse_string(), but without printing an error if the text is damaged.
static func parse_dictionary(text: String) -> Dictionary:
	var json := JSON.new()
	return json.data if json.parse(text) == OK and json.data is Dictionary else {}


## JSON.stringify() does not escape every control character, which would produce invalid JSON.
static func _clean_text(text: String) -> String:
	var needs_cleaning := false
	for i in text.length():
		var c := text.unicode_at(i)
		if c < 32 and c != 9 and c != 10 and c != 13:
			needs_cleaning = true
			break
	if not needs_cleaning:
		return text
	var result := ""
	for i in text.length():
		var c := text.unicode_at(i)
		result += " " if c < 32 and c != 9 and c != 10 and c != 13 else text[i]
	return result
