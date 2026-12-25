extends Node
## TelemetryDeck analytics client, available everywhere as the [code]TelemetryDeck[/code] autoload.
##
## Set the app ID and namespace in Project Settings > TelemetryDeck > Config, then send events:
## [codeblock]
## TelemetryDeck.event("Level.completed", {"Level.number": 3}, 42.5)
## [/codeblock]

## Emitted when the server has accepted a batch of events.
signal events_sent(count: int)
## Emitted when a batch could not be delivered. If [param will_retry] is false, its events were dropped.
signal events_failed(count: int, reason: String, will_retry: bool)

const Events := preload("events.gd")
const Params := preload("params.gd")
const Settings := preload("internal/settings.gd")
const Ingest := preload("internal/ingest.gd")
# Not named "Session" and "EventQueue": as types, these would clash with classes of the game.
const EventQueueScript := preload("internal/event_queue.gd")
const SessionScript := preload("internal/session.gd")
const DeviceEnvironment := preload("internal/environment.gd")
const Durations := preload("internal/durations.gd")
const SafeFile := preload("internal/safe_file.gd")
const BlockingRequest := preload("internal/blocking_request.gd")

const ERROR_CATEGORY_THROWN_EXCEPTION := "thrown-exception"
const ERROR_CATEGORY_USER_INPUT := "user-input"
const ERROR_CATEGORY_APP_STATE := "app-state"

const MAX_BUFFERED_EVENTS := 1000
const MAX_BACKOFF := 300.0
const REQUEST_TIMEOUT_MSEC := 30_000
# iOS kills a game that needs more than about 5 seconds to enter the background.
const BACKGROUND_SEND_MSEC := 3000
# Without a connection by then, nothing is sent. This leaves time for the response: if that is
# missed, the events are sent twice.
const BACKGROUND_CONNECT_MSEC := 2000
# Small enough for the send buffer of the system: writing more could block without a time limit.
const BACKGROUND_BATCH_BYTES := 64 * 1024
const SAVE_INTERVAL_MSEC := 2000
const CHECKPOINT_INTERVAL_MSEC := 60_000

const REQUEST_HEADERS: PackedStringArray = ["Content-Type: application/json; charset=utf-8"]

# Statuses for which sending the same batch again cannot succeed.
const PERMANENT_FAILURES: Array[int] = [400, 401, 403, 404, 413, 422, 501, 505]

const RESERVED_NAMES: Array[String] = [
	"type", "clientuser", "appid", "sessionid", "floatvalue", "receivedat", "istestmode",
	"newsessionbegan", "platform", "systemversion", "majorsystemversion", "majorminorsystemversion",
	"appversion", "buildnumber", "issimulator", "isdebug", "istestflight", "isappstore",
	"modelname", "architecture", "operatingsystem", "targetenvironment",
	"locale", "region", "applanguage", "preferredlanguage", "telemetryclientversion",
	"extensionidentifier",
]

var _config := {}
var _initialized := false
var _disabled := false
var _discard_stored_events := false
var _test_mode := false
var _buffer: Array[Dictionary] = []

var _queue: EventQueueScript
var _session: SessionScript
var _state_path := ""
var _device_id := ""
var _user := ""
var _static_parameters := {}
var _durations := {}
var _background_since := -1.0
var _previous_path := ""

var _http: HTTPRequest
var _sending := 0
var _flushing := false
var _failures := 0
var _next_send_msec := 0
var _paused_until_msec := 0
var _timeout_msec := 0
var _next_save_msec := 0
var _next_checkpoint_msec := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if _initialized or not Settings.value("auto_initialize"):
		return
	if str(Settings.value("app_id")).is_empty():
		_log("No app ID set in Project Settings > TelemetryDeck. Events are kept until initialize() is called.")
		return
	initialize()


## Starts the SDK. Called automatically unless "Auto Initialize" is turned off in Project Settings.
##
## [param options] override the project settings. Supported keys: [code]app_id[/code],
## [code]namespace[/code], [code]base_url[/code], [code]salt[/code], [code]test_mode[/code] (bool),
## [code]default_user[/code], [code]default_parameters[/code], [code]event_prefix[/code],
## [code]parameter_prefix[/code], [code]send_session_started[/code], [code]debug_logging[/code],
## [code]transmit_interval[/code] (seconds) and [code]storage_dir[/code].
##
## Set [code]collect_screen[/code], [code]collect_color_scheme[/code], [code]collect_calendar[/code]
## or [code]collect_engine[/code] to false to leave out these automatic parameters. Parameters that
## the game sets itself are still sent.
##
## Returns false if the configuration is invalid.
func initialize(options: Dictionary = {}) -> bool:
	if _initialized:
		push_error("TelemetryDeck: already initialized.")
		return false
	var config := {
		"app_id": Settings.value("app_id"),
		"namespace": Settings.value("namespace"),
		"base_url": Settings.value("base_url"),
		"salt": Settings.value("salt"),
		"test_mode": _default_test_mode(),
		"send_session_started": Settings.value("send_session_started"),
		"debug_logging": Settings.value("debug_logging"),
		"collect_screen": Settings.value("collect_screen"),
		"collect_color_scheme": Settings.value("collect_color_scheme"),
		"collect_calendar": Settings.value("collect_calendar"),
		"collect_engine": Settings.value("collect_engine"),
		"default_user": "",
		"default_parameters": {},
		"event_prefix": "",
		"parameter_prefix": "",
		"transmit_interval": 10.0,
		"storage_dir": "user://telemetrydeck",
	}
	for key: Variant in options:
		if not config.has(key):
			push_warning("TelemetryDeck: unknown option '%s'." % key)
	config.merge(options, true)
	config["app_id"] = str(config["app_id"]).strip_edges()
	config["namespace"] = str(config["namespace"]).strip_edges()
	config["base_url"] = str(config["base_url"]).strip_edges().trim_suffix("/")

	var problem := _find_config_problem(config)
	if not problem.is_empty():
		push_error("TelemetryDeck: " + problem)
		return false

	_config = config
	_test_mode = bool(config["test_mode"])
	if _user.is_empty():
		_user = str(config["default_user"])
	_static_parameters = DeviceEnvironment.static_parameters(_config)

	var directory := str(config["storage_dir"])
	DirAccess.make_dir_recursive_absolute(directory)
	_state_path = directory.path_join("state.json")
	_queue = EventQueueScript.new(directory.path_join("events.jsonl"))
	var state := _load_state()
	_device_id = str(state.get("device_id", ""))
	_session = SessionScript.new(state, _now)
	# Before anything saves the state again. Durations started before initialize() win.
	if not (_disabled or _discard_stored_events):
		_durations.merge(Durations.from_state(state.get("durations"), _now()))

	_http = HTTPRequest.new()
	# Godot would repeat the request as a GET without the events, which then seem to be delivered.
	_http.max_redirects = 0
	_http.request_completed.connect(_on_request_completed)
	add_child(_http)

	_initialized = true
	if _disabled or _discard_stored_events:
		_queue.clear()
	else:
		_queue.load_from_disk()
	if not _disabled:
		_begin_tracking(not _discard_stored_events)
	elif state.get("durations"):
		# Deletes durations from earlier starts. Without any, no file is created before the player agrees.
		_save_state()

	var buffered := _buffer
	_buffer = []
	for item in buffered:
		_record(item)
	return true


func is_initialized() -> bool:
	return _initialized


## Sends an event. Never blocks: events are queued, stored on disk and sent in batches.
##
## Parameter values can be strings, numbers and booleans; other types are converted to strings.
## [param float_value] is an optional number, such as a score. [param user] overrides the user
## identifier for this event only.
func event(event_name: String, parameters: Dictionary = {}, float_value: Variant = null, user: String = "") -> void:
	_validate(event_name, parameters)
	_send(event_name, parameters, float_value, user)


## Sends all queued events now instead of waiting for the next interval.
func flush() -> void:
	if not _initialized or _disabled:
		return
	_failures = 0
	_next_send_msec = 0
	_flushing = true


## Number of events that are not delivered yet.
func get_pending_count() -> int:
	return _queue.size() if _initialized else _buffer.size()


## Turns analytics off or on. Turning it off deletes all events that are not sent yet.
##
## The setting is not stored: save the player's choice yourself and apply it on every start,
## before calling [method initialize].
func set_analytics_disabled(disabled: bool) -> void:
	if disabled == _disabled:
		return
	_disabled = disabled
	if disabled:
		_buffer.clear()
		_durations.clear()
		_previous_path = ""
		if not _initialized:
			_discard_stored_events = true
			return
		_http.cancel_request()
		_sending = 0
		_flushing = false
		_queue.clear()
		_session.end()
		_save_state()
	elif _initialized:
		_begin_tracking(false)


func is_analytics_disabled() -> bool:
	return _disabled


## Identifies the player, e.g. by an account ID. Only a hash of it leaves the device.
## Pass an empty string to return to the default, a random identifier stored on the device.
func set_user_identifier(user: String) -> void:
	_user = user
	if user.is_empty():
		_user = str(_config.get("default_user", ""))


## Starts a new session and returns its identifier.
func new_session() -> String:
	if not _initialized or _disabled:
		return ""
	_session.start_new()
	_save_state()
	if _config["send_session_started"]:
		_send(Events.SESSION_STARTED)
	return _session.id


func get_session_id() -> String:
	return _session.id if _initialized else ""


func is_test_mode() -> bool:
	return _test_mode


## Reports that the player moved to another screen or scene. If [param source] is omitted,
## the previous destination is used.
func navigation_path_changed(destination: String, source: String = "") -> void:
	if _disabled:
		return
	if source.is_empty():
		source = _previous_path
	_previous_path = destination
	_send(Events.NAVIGATION_PATH_CHANGED, {
		Params.NAVIGATION_SCHEMA_VERSION: "1",
		Params.NAVIGATION_IDENTIFIER: "%s -> %s" % [source, destination],
		Params.NAVIGATION_SOURCE_PATH: source,
		Params.NAVIGATION_DESTINATION_PATH: destination,
	})


## Reports an error. [param id] groups occurrences of the same error, so keep it constant.
## [param category] is one of the [code]ERROR_CATEGORY_*[/code] constants.
func error_occurred(id: String, category: String = "", message: String = "", parameters: Dictionary = {}) -> void:
	_validate("", parameters)
	var all_parameters := {Params.ERROR_ID: id}
	if not category.is_empty():
		all_parameters[Params.ERROR_CATEGORY] = category
	if not message.is_empty():
		all_parameters[Params.ERROR_MESSAGE] = message
	all_parameters.merge(parameters, true)
	_send(Events.ERROR_OCCURRED, all_parameters)


## Starts measuring time for an event. Time in the background, or while the game is closed, is not
## counted by default. Running durations are stored, so they survive a restart.
func start_duration_event(event_name: String, parameters: Dictionary = {}, include_background_time: bool = false) -> void:
	if _disabled:
		return
	_validate(event_name, parameters)
	_durations[event_name] = {
		"start": _now(),
		"parameters": parameters.duplicate(),
		"include_background_time": include_background_time,
	}
	_save_durations()


## Sends an event started with [method start_duration_event], with the elapsed seconds as its value.
func stop_and_send_duration_event(event_name: String, parameters: Dictionary = {}) -> void:
	if not _durations.has(event_name):
		return
	_validate("", parameters)
	var duration: Dictionary = _durations[event_name]
	_durations.erase(event_name)
	_save_durations()
	var seconds := snappedf(maxf(0.0, _now() - duration["start"]), 0.001)
	var all_parameters := {Params.SIGNAL_DURATION_IN_SECONDS: seconds}
	all_parameters.merge(duration["parameters"], true)
	all_parameters.merge(parameters, true)
	_send(event_name, all_parameters, seconds)


func cancel_duration_event(event_name: String) -> void:
	if _durations.erase(event_name):
		_save_durations()


func _process(_delta: float) -> void:
	if not _initialized or _disabled:
		return
	# Ticks instead of a Timer, so Engine.time_scale has no influence.
	var ticks := Time.get_ticks_msec()
	if ticks >= _next_save_msec:
		_next_save_msec = ticks + SAVE_INTERVAL_MSEC
		_queue.save()
	if ticks >= _next_checkpoint_msec:
		_next_checkpoint_msec = ticks + CHECKPOINT_INTERVAL_MSEC
		_session.checkpoint()
		_save_state()
	if _sending > 0 and ticks >= _timeout_msec:
		_http.cancel_request()
		_batch_failed("timeout")
	elif _sending == 0 and ticks >= _next_send_msec and ticks >= _paused_until_msec:
		if _queue.has_waiting():
			_send_batch()
		else:
			_flushing = false


func _notification(what: int) -> void:
	if not _initialized:
		return
	match what:
		NOTIFICATION_APPLICATION_PAUSED:
			_enter_background()
			_send_in_background()
		NOTIFICATION_APPLICATION_RESUMED:
			_enter_foreground()
		NOTIFICATION_EXIT_TREE:
			_enter_background()


func _enter_background() -> void:
	if _background_since < 0.0:
		_background_since = _now()
	if _disabled:
		return
	_session.enter_background()
	_queue.save()
	_save_state()


## Sends what is left, because the player may never come back. The main loop is already stopped, so
## this blocks. The events are on disk by now, in case the system closes the game meanwhile.
func _send_in_background() -> void:
	var ticks := Time.get_ticks_msec()
	if _disabled or _sending > 0 or ticks < _paused_until_msec:
		return
	var deadline := ticks + BACKGROUND_SEND_MSEC
	var connect_deadline := ticks + BACKGROUND_CONNECT_MSEC
	# Also tried after earlier failures, because the device may be online again.
	while _queue.has_waiting() and Time.get_ticks_msec() < connect_deadline:
		var batch := _queue.take_batch(BACKGROUND_BATCH_BYTES)
		if batch.is_empty():
			return
		_sending = batch.size()
		var response := BlockingRequest.post(_url(), REQUEST_HEADERS, _body(batch), connect_deadline, deadline)
		_on_request_completed(response[0], response[1], response[2], response[3])
		if _failures > 0:
			return


func _enter_foreground() -> void:
	if _sending > 0:
		# The request could not continue in the background, but its response may have arrived.
		_timeout_msec = Time.get_ticks_msec() + REQUEST_TIMEOUT_MSEC
	if _background_since >= 0.0:
		var away := maxf(0.0, _now() - _background_since)
		_background_since = -1.0
		for duration: Dictionary in _durations.values():
			if not duration["include_background_time"]:
				duration["start"] += away
	if _disabled:
		return
	var is_new_session := _session.enter_foreground()
	_save_state()
	if is_new_session and _config["send_session_started"]:
		_send(Events.SESSION_STARTED)


func _begin_tracking(may_resume: bool) -> void:
	var is_new_session := _session.begin(may_resume)
	if _session.is_new_install:
		_send(Events.ACQUISITION_NEW_INSTALL_DETECTED)
	if is_new_session and _config["send_session_started"]:
		_send(Events.SESSION_STARTED)
	_save_state()


func _send(event_name: String, parameters: Dictionary = {}, float_value: Variant = null, user: String = "") -> void:
	if _disabled:
		return
	var item := {
		"name": event_name,
		"parameters": parameters.duplicate(),
		"float_value": float_value,
		"user": user,
		"time": _now(),
	}
	if _initialized:
		_record(item)
	elif _buffer.size() < MAX_BUFFERED_EVENTS:
		_buffer.append(item)


func _record(item: Dictionary) -> void:
	var event_name: String = item["name"]
	var event_prefix: String = _config["event_prefix"]
	if not event_name.begins_with(event_prefix) and not event_name.begins_with("TelemetryDeck."):
		event_name = event_prefix + event_name
	event_name = Ingest.sanitize_identifier(event_name)
	if event_name.is_empty():
		push_error("TelemetryDeck: event without a name was dropped.")
		return

	# Later sources win: device information, default parameters, parameters of this event.
	var parameters := _static_parameters.duplicate()
	parameters.merge(DeviceEnvironment.dynamic_parameters(item["time"], _config), true)
	parameters.merge(_session.parameters(), true)
	parameters.merge(_prefixed(_config["default_parameters"]), true)
	parameters.merge(_prefixed(item["parameters"]), true)

	var user: String = item["user"]
	if user.is_empty():
		user = _user
	if user.is_empty():
		user = _get_device_id()
	var core := {
		"appID": _config["app_id"],
		"clientUser": Ingest.hash_user(user, _config["salt"]),
		"sessionID": _session.id,
		"type": event_name,
		"receivedAt": Ingest.iso8601(item["time"]),
		"isTestMode": "true" if _test_mode else "false",
	}
	var float_value: Variant = item["float_value"]
	if float_value is int or float_value is float:
		if is_finite(float_value):
			core["floatValue"] = float(float_value)
	elif float_value != null:
		push_error("TelemetryDeck: float_value of '%s' must be a number." % event_name)

	var line := Ingest.encode(core, parameters)
	if line.is_empty():
		push_error("TelemetryDeck: event '%s' is larger than 1 MB and was dropped." % event_name)
		return
	_session.is_new_install = false
	_queue.add(line)
	if not is_inside_tree():
		# The game is closing, so _process() will not save the event anymore.
		_queue.save()
	_log("Queued %s" % event_name)


func _prefixed(parameters: Dictionary) -> Dictionary:
	var prefix: String = _config["parameter_prefix"]
	if prefix.is_empty():
		return parameters
	var result := {}
	for key: Variant in parameters:
		var key_name := str(key)
		result[key_name if key_name.begins_with("TelemetryDeck.") else prefix + key_name] = parameters[key]
	return result


func _send_batch() -> void:
	var batch := _queue.take_batch()
	if batch.is_empty():
		return
	_sending = batch.size()
	_timeout_msec = Time.get_ticks_msec() + REQUEST_TIMEOUT_MSEC
	var error := _http.request(_url(), REQUEST_HEADERS, HTTPClient.METHOD_POST, _body(batch))
	if error != OK:
		_batch_failed(error_string(error))


func _url() -> String:
	return "%s/v3/%s/" % [_config["base_url"], _config["namespace"]]


func _body(batch: PackedStringArray) -> String:
	return "[" + ",".join(batch) + "]"


func _on_request_completed(result: int, status: int, headers: PackedStringArray, body: PackedByteArray) -> void:
	if _sending == 0:
		return
	if result != HTTPRequest.RESULT_SUCCESS and result != HTTPRequest.RESULT_REDIRECT_LIMIT_REACHED:
		_batch_failed("network error %d" % result)
	elif status >= 200 and status < 300:
		var count := _sending
		_batch_settled()
		_log("Sent %d events" % count)
		events_sent.emit(count)
	elif status in PERMANENT_FAILURES:
		var count := _sending
		var reason := "HTTP %d: %s" % [status, body.get_string_from_utf8().left(500)]
		_batch_settled()
		push_error("TelemetryDeck: the server rejected %d events, dropping them. %s" % [count, reason])
		events_failed.emit(count, reason, false)
	else:
		var retry_after := _retry_after(headers)
		if retry_after > 0.0:
			_paused_until_msec = Time.get_ticks_msec() + int(retry_after * 1000.0)
		_batch_failed("HTTP %d" % status)


func _batch_settled() -> void:
	_sending = 0
	_failures = 0
	_queue.settle_batch()
	_schedule_next_send(0.0 if _flushing else float(_config["transmit_interval"]))


func _batch_failed(reason: String) -> void:
	var count := _sending
	_sending = 0
	_flushing = false
	_failures += 1
	_queue.return_batch()
	# At least one second, so an interval of 0 does not retry on every frame.
	var delay := maxf(float(_config["transmit_interval"]), 1.0) * pow(2.0, mini(_failures, 16))
	_schedule_next_send(minf(delay, MAX_BACKOFF))
	_log("Sending %d events failed, will retry: %s" % [count, reason])
	events_failed.emit(count, reason, true)


func _schedule_next_send(delay: float) -> void:
	_next_send_msec = Time.get_ticks_msec() + int(delay * 1000.0)


func _retry_after(headers: PackedStringArray) -> float:
	for header in headers:
		if header.to_lower().begins_with("retry-after:"):
			var text := header.get_slice(":", 1).strip_edges()
			if text.is_valid_float():
				return clampf(text.to_float(), 0.0, MAX_BACKOFF)
	return 0.0


func _get_device_id() -> String:
	if _device_id.is_empty():
		_device_id = Ingest.uuid_v4()
		_save_state()
	return _device_id


func _load_state() -> Dictionary:
	if not FileAccess.file_exists(_state_path):
		return {}
	return Ingest.parse_dictionary(FileAccess.get_file_as_string(_state_path))


func _save_state() -> void:
	var state := _session.state.duplicate()
	state["device_id"] = _device_id
	# In the background, the game was last in the foreground when it left.
	var seen_at := _background_since if _background_since >= 0.0 else _now()
	state["durations"] = Durations.to_state(_durations, seen_at)
	if not SafeFile.replace(_state_path, [JSON.stringify(state)]):
		_log("Cannot write to %s" % _state_path)


## Before initialize(), the stored state is not loaded yet and must not be overwritten.
func _save_durations() -> void:
	if _initialized:
		_save_state()


func _find_config_problem(config: Dictionary) -> String:
	if config["app_id"] == "":
		return "app_id must not be empty. Get it from the TelemetryDeck dashboard."
	if not Ingest.is_valid_identifier(config["namespace"]):
		return "namespace must not be empty and may only contain letters, digits, '.', '_' and '-'."
	if config["namespace"] == "w":
		return "the namespace 'w' is reserved."
	if not (config["base_url"].begins_with("https://") or config["base_url"].begins_with("http://")):
		return "base_url must start with https:// or http://."
	if not config["default_parameters"] is Dictionary:
		return "default_parameters must be a Dictionary."
	return ""


func _default_test_mode() -> bool:
	match int(Settings.value("test_mode")):
		Settings.TestMode.ON:
			return true
		Settings.TestMode.OFF:
			return false
		_:
			return OS.is_debug_build()


## Warns about names that TelemetryDeck reserves or does not accept. An empty event name is not checked.
func _validate(event_name: String, parameters: Dictionary) -> void:
	if not OS.is_debug_build():
		return
	if not event_name.is_empty():
		_validate_name("Event name", event_name, Events)
	for key: Variant in parameters:
		_validate_name("Parameter", str(key), Params)
		if Ingest.json_value(parameters[key]) == null:
			push_warning("TelemetryDeck: Parameter '%s' has a value that cannot be sent." % key)


func _validate_name(kind: String, text: String, known: GDScript) -> void:
	var lowercase := text.to_lower()
	if lowercase.begins_with("telemetrydeck.") and not text in known.get_script_constant_map().values():
		push_warning("TelemetryDeck: %s '%s' uses the reserved prefix 'TelemetryDeck.'." % [kind, text])
	elif lowercase in RESERVED_NAMES:
		push_warning("TelemetryDeck: %s '%s' is reserved." % [kind, text])
	elif not Ingest.is_valid_identifier(text):
		push_warning("TelemetryDeck: %s '%s' may only contain letters, digits, '.', '_' and '-'." % [kind, text])


func _log(message: String) -> void:
	if _config.get("debug_logging", Settings.value("debug_logging")):
		print("TelemetryDeck: ", message)


## Overridden in tests.
func _now() -> float:
	return Time.get_unix_time_from_system()
