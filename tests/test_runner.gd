extends Node
## Runs every method whose name starts with "test_". Usage:
## godot --headless --path . res://tests/test_runner.tscn
## Append "-- 0/3" to run only the first of three parts, so parts can run in parallel.
## Set TELEMETRYDECK_DUMP to a file path to store all request bodies, one per line.

const Client := preload("res://tests/test_client.gd")
const MockServer := preload("res://tests/mock_server.gd")
const Ingest := preload("res://addons/telemetrydeck/internal/ingest.gd")
const DeviceEnvironment := preload("res://addons/telemetrydeck/internal/environment.gd")
const Params := preload("res://addons/telemetrydeck/params.gd")
const Events := preload("res://addons/telemetrydeck/events.gd")
const Settings := preload("res://addons/telemetrydeck/internal/settings.gd")
const BlockingRequest := preload("res://addons/telemetrydeck/internal/blocking_request.gd")
const SafeFile := preload("res://addons/telemetrydeck/internal/safe_file.gd")
const EventQueueScript := preload("res://addons/telemetrydeck/internal/event_queue.gd")
const ExportChecks := preload("res://addons/telemetrydeck/internal/export_checks.gd")

## The parameters that each setting turns off. Written out, so a change in the SDK is noticed.
const COLLECT_GROUPS := {
	"collect_screen": [
		"TelemetryDeck.Device.Screens.Primary.width", "TelemetryDeck.Device.Screens.Primary.height",
		"TelemetryDeck.Device.Screens.Primary.resolution", "TelemetryDeck.Device.Screens.All.count",
		"TelemetryDeck.Device.screenResolutionWidth", "TelemetryDeck.Device.screenResolutionHeight",
		"TelemetryDeck.Device.screenScaleFactor",
	],
	"collect_color_scheme": ["TelemetryDeck.UserPreference.colorScheme"],
	"collect_calendar": [
		"TelemetryDeck.Calendar.dayOfMonth", "TelemetryDeck.Calendar.dayOfWeek",
		"TelemetryDeck.Calendar.dayOfYear", "TelemetryDeck.Calendar.weekOfYear",
		"TelemetryDeck.Calendar.isWeekend", "TelemetryDeck.Calendar.monthOfYear",
		"TelemetryDeck.Calendar.quarterOfYear", "TelemetryDeck.Calendar.hourOfDay",
	],
	"collect_engine": ["Godot.version", "Godot.renderingMethod"],
}
const OTHER_PARAMETERS := [
	"appID", "clientUser", "sessionID", "type", "receivedAt", "isTestMode",
	"TelemetryDeck.SDK.name", "TelemetryDeck.SDK.version", "TelemetryDeck.SDK.nameAndVersion",
	"TelemetryDeck.SDK.buildType", "TelemetryDeck.RunContext.isDebug", "TelemetryDeck.RunContext.locale",
	"TelemetryDeck.RunContext.language", "TelemetryDeck.Device.architecture", "TelemetryDeck.Device.timeZone",
	"TelemetryDeck.Device.platform", "TelemetryDeck.Device.operatingSystem", "TelemetryDeck.AppInfo.version",
	"TelemetryDeck.UserPreference.language", "TelemetryDeck.Acquisition.firstSessionDate",
	"TelemetryDeck.Retention.totalSessionsCount", "TelemetryDeck.Retention.distinctDaysUsed",
	"TelemetryDeck.Retention.distinctDaysUsedLastMonth",
]
## Depend on the device that runs the tests and on earlier sessions.
const OPTIONAL_PARAMETERS := [
	"TelemetryDeck.Device.modelName", "TelemetryDeck.Device.systemVersion",
	"TelemetryDeck.Device.systemMajorVersion", "TelemetryDeck.Device.systemMajorMinorVersion",
	"TelemetryDeck.UserPreference.region", "TelemetryDeck.Retention.averageSessionSeconds",
]

var _server: MockServer
var _directory := ""
var _checks := 0
var _failures := 0
var _current := ""
var _dump: FileAccess


func _ready() -> void:
	var dump_path := OS.get_environment("TELEMETRYDECK_DUMP")
	if not dump_path.is_empty():
		_dump = FileAccess.open(dump_path, FileAccess.WRITE)
	var arguments := OS.get_cmdline_user_args()
	var part := arguments[0].split("/") if not arguments.is_empty() else PackedStringArray(["0", "1"])
	var index := -1
	var count := 0
	for method in get_method_list():
		if method["name"].begins_with("test_"):
			index += 1
			if index % part[1].to_int() != part[0].to_int():
				continue
			count += 1
			_current = method["name"]
			DeviceEnvironment.display = DisplayServer
			_directory = "user://telemetrydeck_tests/%s" % Ingest.uuid_v4()
			_server = MockServer.new()
			add_child(_server)
			@warning_ignore("redundant_await")
			await call(_current)
			if _dump:
				for request in _server.requests:
					_dump.store_line(request["body"])
			_server.free()
			_remove_directory(_directory)
	print("%d tests, %d checks, %d failures" % [count, _checks, _failures])
	get_tree().quit(1 if _failures > 0 or _checks == 0 else 0)


func test_event_format() -> void:
	var client := _client({"salt": "pepper"})
	client.event("Level.completed", {"Level.number": 3, "Level.perfect": true, "Level.ratio": 0.5}, 42)
	await _flush(client)
	var request: Dictionary = _server.requests[0]
	_equal(request["head"].get_slice("\r\n", 0), "POST /v3/test.ns/ HTTP/1.1")
	_check(request["head"].to_lower().contains("content-type: application/json"), "content type")
	var event := _find("Level.completed")
	_equal(event["appID"], "APP")
	_equal(event["clientUser"], "player-1pepper".sha256_text())
	_equal(event["sessionID"], client.get_session_id())
	_equal(event["isTestMode"], "true")
	_equal(event["floatValue"], 42.0)
	_equal(event["Level.perfect"], true)
	_equal(event["Level.ratio"], 0.5)
	_equal(event[Params.SDK_NAME], "GodotSDK")
	_equal(event[Params.APP_INFO_VERSION], "1.2.3")
	_check(request["body"].contains('"Level.number":3,'), "integers stay integers")
	_check(RegEx.create_from_string("^\\d{4}-\\d\\d-\\d\\dT\\d\\d:\\d\\d:\\d\\d\\.\\d{3}Z$").search(event["receivedAt"]) != null, "date")
	client.free()


func test_invalid_input_is_cleaned() -> void:
	var client := _client()
	client.event("Level finished!", {
		"my key": 1, "my_key": 2, "": 3, "ключ": "значение",
		"nan": NAN, "inf": INF, "null": null, "node": self,
		"control": "a\u0001b\vc\"\\\n", "vector": Vector2(1, 2), "type": "x", "name": &"string name",
	}, NAN)
	await _flush(client)
	var event := _find("Level_finished_")
	_equal(event["my_key"], 2.0)
	_equal(event["____"], "значение")
	_equal(event["control"], "a b c\"\\\n")
	_equal(event["name"], "string name")
	_check(event["vector"] is String, "vector is a string")
	for key: String in ["", "nan", "inf", "null", "node", "floatValue"]:
		_check(not event.has(key), "'%s' is skipped" % key)
	client.free()


func test_oversized_event_is_dropped() -> void:
	var client := _client()
	var before := client.get_pending_count()
	client.event("Big", {"data": "x".repeat(1_000_001)})
	_equal(client.get_pending_count(), before)
	client.free()


func test_first_and_second_launch() -> void:
	var client := _client({"default_user": ""})
	await _flush(client)
	var types := _server.events().map(func(event: Dictionary) -> String: return event["type"])
	_equal(types, [Events.ACQUISITION_NEW_INSTALL_DETECTED, Events.SESSION_STARTED])
	_equal(_server.events()[0][Params.ACQUISITION_IS_NEW_INSTALL], true)
	_check(not _server.events()[1].has(Params.ACQUISITION_IS_NEW_INSTALL), "only the first event")
	var first: Dictionary = _server.events()[0]
	client.time_offset = 100.0
	client.free()

	_server.requests.clear()
	client = _client({"default_user": ""}, 4000.0)
	await _flush(client)
	_equal(_server.events().size(), 1)
	var event := _find(Events.SESSION_STARTED)
	_equal(event["clientUser"], first["clientUser"])
	_check(event["sessionID"] != first["sessionID"], "new session")
	_equal(event[Params.RETENTION_TOTAL_SESSIONS_COUNT], 2.0)
	_check(absf(event[Params.RETENTION_PREVIOUS_SESSION_SECONDS] - 100.0) <= 2.0, "previous session length")
	client.free()


func test_quick_relaunch_continues_session() -> void:
	var client := _client()
	var id := client.get_session_id()
	client.free()
	client = _client({}, 60.0)
	_equal(client.get_session_id(), id)
	client.free()


func test_background() -> void:
	var client := _client()
	var id := client.get_session_id()
	client.start_duration_event("Level")
	client.start_duration_event("Total", {}, true)
	_pause(client)
	client.time_offset += 100.0
	client.notification(NOTIFICATION_APPLICATION_RESUMED)
	_equal(client.get_session_id(), id)
	client.time_offset += 10.0
	client.stop_and_send_duration_event("Level", {"Level.number": 1})
	client.stop_and_send_duration_event("Total")
	_pause(client)
	client.time_offset += 301.0
	client.notification(NOTIFICATION_APPLICATION_RESUMED)
	_check(client.get_session_id() != id, "new session after 5 minutes")
	await _flush(client)
	_check(absf(_find("Level")["floatValue"] - 10.0) < 1.0, "background time excluded")
	_check(absf(_find("Total")["floatValue"] - 110.0) < 1.0, "background time included")
	_equal(_find("Level")[Params.SIGNAL_DURATION_IN_SECONDS], _find("Level")["floatValue"])
	client.free()


func test_events_are_sent_in_the_background() -> void:
	var client := _client()
	client.event("Last", {"text": "x".repeat(40_000)})
	client.event("Second.batch", {"text": "ж".repeat(20_000)})
	_pause(client)
	_equal(client.get_pending_count(), 0)
	_equal(_server.requests.size(), 2)
	_equal(_server.events().size(), 4)
	_check(_server.requests[0]["head"].begins_with("POST /v3/test.ns/ HTTP/1.1"), "path")
	_check(_server.requests[0]["head"].to_lower().contains("content-type: application/json"), "content type")
	_check(not FileAccess.file_exists(_directory.path_join("events.jsonl")), "not sent again after a restart")

	client.notification(NOTIFICATION_APPLICATION_RESUMED)
	client.event("Afterwards")
	await _flush(client)
	_equal(_server.events().size(), 5)
	client.free()


func test_sending_in_the_background_fails() -> void:
	_server.responses = [{"status": 503}]
	var client := _client()
	_server.start_thread()
	client.notification(NOTIFICATION_APPLICATION_PAUSED)
	_equal(client.get_pending_count(), 2)
	_equal(_server.requests.size(), 1)
	# The next time, it is tried again without waiting for the retry delay.
	client.notification(NOTIFICATION_APPLICATION_RESUMED)
	client.notification(NOTIFICATION_APPLICATION_PAUSED)
	_equal(client.get_pending_count(), 0)
	_equal(_server.requests.size(), 2)

	# Unless the server asked for a delay.
	client.notification(NOTIFICATION_APPLICATION_RESUMED)
	_server.responses = [{"status": 503, "headers": ["Retry-After: 60"]}]
	client.event("Later")
	for i in 2:
		client.notification(NOTIFICATION_APPLICATION_PAUSED)
		client.notification(NOTIFICATION_APPLICATION_RESUMED)
	_server.stop_thread()
	_equal(_server.requests.size(), 3)
	_equal(client.get_pending_count(), 1)
	client.free()


func test_background_time_limits() -> void:
	var client := _client()
	_server.silent = true
	var start := Time.get_ticks_msec()
	client.notification(NOTIFICATION_APPLICATION_PAUSED)
	var elapsed := Time.get_ticks_msec() - start
	_check(elapsed >= 2900 and elapsed < 3500, "stops after 3 seconds, took %d ms" % elapsed)
	_equal(client.get_pending_count(), 2)
	client.free()

	# The server never answers the TLS handshake, so there is no connection.
	client = _client({"base_url": "https://127.0.0.1:%d" % _server.port})
	start = Time.get_ticks_msec()
	client.notification(NOTIFICATION_APPLICATION_PAUSED)
	elapsed = Time.get_ticks_msec() - start
	_check(elapsed >= 1900 and elapsed < 2500, "connecting stops after 2 seconds, took %d ms" % elapsed)
	_equal(client.get_pending_count(), 2)
	client.free()


func test_background_leaves_running_request_alone() -> void:
	var client := _client()
	client.flush()
	client._process(0.0)
	client.event("Later")
	client.notification(NOTIFICATION_APPLICATION_PAUSED)
	client._timeout_msec = 0
	client.notification(NOTIFICATION_APPLICATION_RESUMED)
	await client.events_sent
	await get_tree().process_frame
	await _flush(client)
	_equal(_server.events().size(), 3)
	client.free()


func test_parse_url() -> void:
	_equal(BlockingRequest.parse_url("https://a.example/v3/ns/"), {"tls": true, "host": "a.example", "port": 443, "path": "/v3/ns/"})
	_equal(BlockingRequest.parse_url("http://a.example:81/x/v3/ns/"), {"tls": false, "host": "a.example", "port": 81, "path": "/x/v3/ns/"})
	_equal(BlockingRequest.parse_url("http://[::1]/v3/ns/"), {"tls": false, "host": "::1", "port": 80, "path": "/v3/ns/"})
	_equal(BlockingRequest.parse_url("http://[::1]:81/v3/ns/")["port"], 81)


func test_durations_survive_restart() -> void:
	var client := _client()
	client.start_duration_event("Level", {"Level.number": 3, "Level.ratio": 2.0, "Level.name": "a"})
	client.start_duration_event("Total", {}, true)
	client.start_duration_event("Cancelled")
	client.start_duration_event("Stopped")
	client.cancel_duration_event("Cancelled")
	client.stop_and_send_duration_event("Stopped")
	client.time_offset += 10.0
	client.free()

	client = _client({}, 1010.0)
	client.time_offset += 5.0
	for event_name: String in ["Level", "Total", "Cancelled", "Stopped"]:
		client.stop_and_send_duration_event(event_name)
	await _flush(client)
	_check(absf(_find("Level")["floatValue"] - 15.0) < 1.0, "closed time excluded")
	_check(absf(_find("Total")["floatValue"] - 1015.0) < 1.0, "closed time included")
	_equal(_server.events().filter(func(event: Dictionary) -> bool: return event["type"] == "Stopped").size(), 1)
	_equal(_server.events().filter(func(event: Dictionary) -> bool: return event["type"] == "Cancelled").size(), 0)
	var body: String = _server.requests[-1]["body"]
	_check(body.contains('"Level.number":3,') or body.contains('"Level.number":3}'), "integer stays an integer")
	# Godot 4.3 writes 2.0 as 2, later versions as 2.0.
	var ratio := '"Level.ratio":' + JSON.stringify(2.0)
	_check(body.contains(ratio + ",") or body.contains(ratio + "}"), "float stays a float")
	client.free()


func test_durations_after_closing_in_the_background() -> void:
	var client := _client()
	client.start_duration_event("Level")
	client.time_offset += 10.0
	_pause(client)
	client.time_offset += 100.0
	# Saves the state while the game is in the background.
	client.new_session()
	# The game is killed without leaving the tree first.
	remove_child(client)
	client._initialized = false
	client.free()

	client = _client({}, 500.0)
	client.stop_and_send_duration_event("Level")
	await _flush(client)
	_check(absf(_find("Level")["floatValue"] - 10.0) < 1.0, "background and closed time excluded")
	client.free()


func test_disabling_deletes_stored_durations() -> void:
	var client := _client()
	client.start_duration_event("Level")
	client.free()

	client = Client.new()
	add_child(client)
	client.set_analytics_disabled(true)
	client.initialize(_options())
	_check(not FileAccess.get_file_as_string(_directory.path_join("state.json")).contains("Level"), "deleted from the file")
	client.free()

	client = _client()
	client.stop_and_send_duration_event("Level")
	# Without an event, there would be nothing to wait for.
	client.event("Probe")
	await _flush(client)
	_equal(_server.events().filter(func(event: Dictionary) -> bool: return event["type"] == "Level").size(), 0)
	client.free()


func test_offline_events_survive_restart() -> void:
	var client := _client({"base_url": "http://127.0.0.1:1"})
	client.event("Offline", {"n": 7})
	client.flush()
	var failure := await _next_failure(client)
	_equal(failure[2], true)
	client.free()
	client = _client()
	client.event("Online")
	await _flush(client)
	_equal(_find("Offline")["n"], 7.0)
	_check(_server.requests[0]["body"].contains('"n":7,'), "integers survive the restart")
	_equal(_server.events()[-1]["type"], "Online")
	client.free()
	client = _client()
	_equal(client.get_pending_count(), 0)
	client.free()


func test_damaged_files() -> void:
	DirAccess.make_dir_recursive_absolute(_directory)
	_write("state.json", "{\"sessions\": 5, \"resum")
	_write("events.jsonl", "{\"type\":\"Good\"}\n{\"type\":\"Cut of")
	var client := _client()
	client.event("New")
	client._queue.save()
	await _flush(client)
	var types := _server.events().map(func(event: Dictionary) -> String: return event["type"])
	_check("Good" in types and "New" in types, "valid events are kept")
	_equal(types.size(), 4)
	client.free()


func test_damaged_event_does_not_affect_others() -> void:
	DirAccess.make_dir_recursive_absolute(_directory)
	# The second line was cut off and continued with another event.
	_write("events.jsonl", '{"type":"First"}\n{"type":"Cut{"type":"Lost"}\n{"type":"Third"}\n')
	var client := _client()
	client.event("New")
	_server.responses = [{"status": 503}]
	client.flush()
	await _next_failure(client)
	await _flush(client)
	var types := _server.events().slice(-5).map(func(event: Dictionary) -> String: return event["type"])
	_equal(types, ["First", "Third", Events.ACQUISITION_NEW_INSTALL_DETECTED, Events.SESSION_STARTED, "New"])
	_equal(client.get_pending_count(), 0)
	client.free()


func test_only_damaged_events() -> void:
	DirAccess.make_dir_recursive_absolute(_directory)
	var path := _directory.path_join("events.jsonl")
	_write("events.jsonl", "{damaged}\n".repeat(150))
	var queue := EventQueueScript.new(path)
	queue.load_from_disk()
	_equal(queue.take_batch().size(), 0)
	_equal(queue.size(), 0)
	queue.save()
	_check(not FileAccess.file_exists(path), "file deleted")

	# More damaged events than fit into one batch, before an intact one.
	_write("events.jsonl", "{damaged}\n".repeat(150) + '{"type":"Intact"}\n')
	queue.load_from_disk()
	_equal(queue.take_batch(1000), PackedStringArray(['{"type":"Intact"}']))
	queue.return_batch()
	_equal(queue.size(), 1)


func test_full_disk() -> void:
	var state_path := _directory.path_join("state.json")
	var events_path := _directory.path_join("events.jsonl")
	var client := _client({"default_user": ""})
	client._queue.save()
	var state := FileAccess.get_file_as_string(state_path)
	var events := FileAccess.get_file_as_string(events_path)
	_check(state.contains(client._device_id) and events.count("\n") == 2, "stored before")

	SafeFile.capacity = 20
	client.event("While.full")
	client._queue.save()
	_equal(FileAccess.get_file_as_string(events_path), events)
	client._queue._needs_rewrite = true
	client._queue.save()
	_equal(FileAccess.get_file_as_string(events_path), events)
	client.start_duration_event("Level")
	_equal(FileAccess.get_file_as_string(state_path), state)
	_check(not FileAccess.file_exists(state_path + ".tmp"), "incomplete file deleted")

	# There is space again.
	SafeFile.capacity = -1
	client._queue._needs_rewrite = false
	client._queue.save()
	_check(FileAccess.get_file_as_string(events_path).begins_with(events), "appended")
	_equal(FileAccess.get_file_as_string(events_path).count("\n"), 3)
	client.free()
	client = _client({"default_user": ""})
	_equal(client.get_pending_count(), 3)
	await _flush(client)
	_find("While.full")
	client.free()


func test_float_value_is_reserved() -> void:
	var client := _client()
	client.event("Text", {"floatValue": "abc"})
	client.event("Number", {"floatValue": "abc"}, 1.5)
	await _flush(client)
	_check(not _find("Text").has("floatValue"), "a parameter cannot set floatValue")
	_equal(_find("Number")["floatValue"], 1.5)
	client.free()


func test_missing_last_newline() -> void:
	DirAccess.make_dir_recursive_absolute(_directory)
	_write("events.jsonl", "{\"type\":\"Good\"}")
	var client := _client({"base_url": "http://127.0.0.1:1"})
	client.event("New")
	client.free()
	client = _client()
	await _flush(client)
	_find("Good")
	_find("New")
	client.free()


func test_zero_interval_backs_off() -> void:
	var client := _client({"base_url": "http://127.0.0.1:1", "transmit_interval": 0.0})
	await _next_failure(client)
	_check(client._next_send_msec - Time.get_ticks_msec() > 500, "retries are delayed")
	client.free()


func test_server_errors() -> void:
	_server.responses = [{"status": 503, "headers": ["Retry-After: 1"]}]
	var client := _client()
	client.flush()
	var failure := await _next_failure(client)
	_equal(failure.slice(1), ["HTTP 503", true])
	_equal(client.get_pending_count(), 2)
	var start := Time.get_ticks_msec()
	await _flush(client)
	_check(Time.get_ticks_msec() - start >= 900, "Retry-After is respected by flush()")
	_equal(client.get_pending_count(), 0)

	_server.responses = [{"status": 422}]
	client.event("Rejected")
	client.flush()
	failure = await _next_failure(client)
	_equal(failure[2], false)
	_equal(client.get_pending_count(), 0)
	client.free()


func test_redirect_does_not_lose_events() -> void:
	_server.responses = [{"status": 301, "headers": ["Location: http://127.0.0.1:%d/moved/" % _server.port]}]
	var client := _client()
	client.flush()
	var failure := await _next_failure(client)
	_equal(failure.slice(1), ["HTTP 301", true])
	_equal(client.get_pending_count(), 2)
	client.free()


func test_time_scale_does_not_shorten_timeout() -> void:
	_server.silent = true
	var client := _client()
	var reasons := []
	client.events_failed.connect(func(_count: int, reason: String, _retry: bool) -> void: reasons.append(reason))
	Engine.time_scale = 1000.0
	client.flush()
	await get_tree().create_timer(0.3, true, false, true).timeout
	Engine.time_scale = 1.0
	_equal(reasons, [])
	client._timeout_msec = Time.get_ticks_msec()
	await get_tree().process_frame
	await get_tree().process_frame
	_equal(reasons, ["timeout"])
	_equal(client.get_pending_count(), 2)
	client.free()


func test_navigation_while_disabled_is_forgotten() -> void:
	var client := _client()
	client.navigation_path_changed("Before")
	client.set_analytics_disabled(true)
	client.navigation_path_changed("Secret")
	client.set_analytics_disabled(false)
	client.navigation_path_changed("Menu")
	await _flush(client)
	_equal(_find(Events.NAVIGATION_PATH_CHANGED)[Params.NAVIGATION_SOURCE_PATH], "")
	client.free()


func test_event_after_leaving_the_tree_is_saved() -> void:
	var client := _client()
	remove_child(client)
	client.event("Goodbye")
	client.free()
	client = _client()
	await _flush(client)
	_find("Goodbye")
	client.free()


func test_large_queue_is_sent_in_order() -> void:
	var client := _client()
	for i in 250:
		client.event("Many", {"i": i})
	while client.get_pending_count() > 0:
		await _flush(client)
	_equal(_server.requests.map(func(request: Dictionary) -> int: return request["events"].size()), [100, 100, 52])
	var numbers := _server.events().slice(2).map(func(event: Dictionary) -> int: return int(event["i"]))
	_equal(numbers, range(250))
	client.free()


func test_queue_limit() -> void:
	var client := _client()
	client._queue.limit = 5
	for i in 20:
		client.event("Many", {"i": i})
	_equal(client.get_pending_count(), 5)
	client.free()
	client = _client()
	_equal(client.get_pending_count(), 5)
	await _flush(client)
	_equal(int(_server.events()[0]["i"]), 15)
	client.free()


func test_events_before_initialize() -> void:
	var client := Client.new()
	add_child(client)
	client.event("Early")
	_equal(client.get_pending_count(), 1)
	_check(client.initialize(_options()), "initialize")
	await _flush(client)
	_find("Early")
	client.free()


func test_disabling() -> void:
	var client := _client()
	client.event("Secret")
	client._queue.save()
	client.flush()
	await get_tree().process_frame
	client.set_analytics_disabled(true)
	client.event("Ignored")
	_equal(client.get_pending_count(), 0)
	_check(not FileAccess.file_exists(_directory.path_join("events.jsonl")), "file deleted")
	client.set_analytics_disabled(false)
	_server.requests.clear()
	await _flush(client)
	_equal(_server.events().size(), 1)
	_find(Events.SESSION_STARTED)
	client.free()


func test_disabling_deletes_leftover_file() -> void:
	DirAccess.make_dir_recursive_absolute(_directory)
	var path := _directory.path_join("events.jsonl.tmp")
	# The game crashed while it was writing this file.
	_write("events.jsonl.tmp", '{"type":"Secret"}\n')
	var client := _client()
	client.set_analytics_disabled(true)
	_check(not FileAccess.file_exists(path), "deleted when disabled")
	client.free()

	_write("events.jsonl.tmp", '{"type":"Secret"}\n')
	client = Client.new()
	add_child(client)
	client.set_analytics_disabled(true)
	client.initialize(_options())
	_check(not FileAccess.file_exists(path), "deleted when disabled before initialize()")
	client.free()


func test_disabled_before_initialize() -> void:
	var client := Client.new()
	add_child(client)
	client.set_analytics_disabled(true)
	client.event("Ignored")
	client.initialize(_options())
	_equal(client.get_pending_count(), 0)
	client.start_duration_event("Ignored")
	client.notification(NOTIFICATION_APPLICATION_PAUSED)
	client.notification(NOTIFICATION_APPLICATION_RESUMED)
	_equal(DirAccess.get_files_at(_directory).size(), 0)
	client.set_analytics_disabled(false)
	await _flush(client)
	_equal(_server.events().size(), 2)
	client.free()


func test_presets_and_prefixes() -> void:
	var client := _client({"event_prefix": "Game.", "parameter_prefix": "P.", "default_parameters": {"a": 1, "b": 1}})
	client.navigation_path_changed("Menu")
	client.navigation_path_changed("Level1")
	client.error_occurred("save-failed", client.ERROR_CATEGORY_APP_STATE, "Disk full")
	client.event("done", {"b": 2})
	await _flush(client)
	_equal(_server.events()[3][Params.NAVIGATION_IDENTIFIER], "Menu -> Level1")
	_equal(_find(Events.ERROR_OCCURRED)[Params.ERROR_ID], "save-failed")
	_equal(_find("Game.done")["P.a"], 1.0)
	_equal(_find("Game.done")["P.b"], 2.0)
	client.free()


func test_works_while_paused() -> void:
	get_tree().paused = true
	Engine.time_scale = 0.0
	process_mode = Node.PROCESS_MODE_ALWAYS
	var client := _client()
	await _flush(client)
	_equal(_server.events().size(), 2)
	get_tree().paused = false
	Engine.time_scale = 1.0
	client.free()


func test_calendar_and_formatting() -> void:
	# Wednesday, 2026-12-23 14:00
	var date := DeviceEnvironment.calendar(Time.get_unix_time_from_datetime_string("2026-12-23T14:00:00"))
	_equal(date[Params.CALENDAR_DAY_OF_WEEK], 3)
	_equal(date[Params.CALENDAR_DAY_OF_YEAR], 357)
	_equal(date[Params.CALENDAR_WEEK_OF_YEAR], 52)
	_equal(date[Params.CALENDAR_QUARTER_OF_YEAR], 4)
	_equal(date[Params.CALENDAR_HOUR_OF_DAY], 15)
	_equal(date[Params.CALENDAR_IS_WEEKEND], false)
	# The week from December 27 contains January 1, so it is week 1.
	date = DeviceEnvironment.calendar(Time.get_unix_time_from_datetime_string("2026-12-27T00:00:00"))
	_equal(date[Params.CALENDAR_WEEK_OF_YEAR], 1)
	_equal(date[Params.CALENDAR_DAY_OF_WEEK], 7)
	_equal(DeviceEnvironment.time_zone(0), "UTC+0")
	_equal(DeviceEnvironment.time_zone(330), "UTC+5:30")
	_equal(DeviceEnvironment.time_zone(-210), "UTC-3:30")
	_equal(Ingest.iso8601(0.9996), "1970-01-01T00:00:01.000Z")


func test_default_parameters_are_complete() -> void:
	DeviceEnvironment.display = FakeDisplay.new()
	var event := await _probe()
	var expected: Array = OTHER_PARAMETERS.duplicate()
	for group: Array in COLLECT_GROUPS.values():
		expected.append_array(group)
	for key: String in expected:
		_check(event.has(key), "'%s' is sent" % key)
	for key: String in event:
		_check(key in expected or key in OPTIONAL_PARAMETERS, "'%s' is expected" % key)
	_equal(event[Params.SCREENS_PRIMARY_RESOLUTION], "3000,2000")
	_equal(event[Params.SCREENS_ALL_COUNT], 2.0)
	_equal(event[Params.DEVICE_SCREEN_RESOLUTION_WIDTH], "1500.0")
	_equal(event[Params.DEVICE_SCREEN_SCALE_FACTOR], "2.0")
	_equal(event[Params.USER_PREFERENCE_COLOR_SCHEME], "Dark")


func test_collect_settings_remove_only_their_group() -> void:
	DeviceEnvironment.display = FakeDisplay.new()
	var complete := await _probe()
	for setting: String in COLLECT_GROUPS:
		var event := await _probe({setting: false})
		_equal(_missing_keys(complete, event), _sorted(COLLECT_GROUPS[setting]))
		_equal(_missing_keys(event, complete), [])


func test_all_collect_settings_off() -> void:
	var display := FakeDisplay.new()
	DeviceEnvironment.display = display
	var event := await _probe(_all_collect_settings(false))
	for group: Array in COLLECT_GROUPS.values():
		for key: String in group:
			_check(not event.has(key), "'%s' is not sent" % key)
	for key: String in OTHER_PARAMETERS:
		_check(event.has(key), "'%s' is sent" % key)
	_equal(display.calls, 0)


func test_initialize_overrides_collect_project_settings() -> void:
	DeviceEnvironment.display = FakeDisplay.new()
	for setting: String in COLLECT_GROUPS:
		var key: String = COLLECT_GROUPS[setting][0]
		ProjectSettings.set_setting(Settings.PREFIX + setting, false)
		_check(not (await _probe()).has(key), "%s is off in the project settings" % setting)
		_check((await _probe({setting: true})).has(key), "%s is turned on by initialize()" % setting)
		ProjectSettings.set_setting(Settings.PREFIX + setting, true)
		_check(not (await _probe({setting: false})).has(key), "%s is turned off by initialize()" % setting)
		ProjectSettings.set_setting(Settings.PREFIX + setting, null)


func test_own_parameters_are_sent_when_group_is_off() -> void:
	DeviceEnvironment.display = FakeDisplay.new()
	var options := _all_collect_settings(false)
	options["default_parameters"] = {Params.SCREENS_PRIMARY_WIDTH: 1, "Godot.version": "own"}
	var event := await _probe(options, {Params.USER_PREFERENCE_COLOR_SCHEME: "own", Params.CALENDAR_HOUR_OF_DAY: 99})
	_equal(event[Params.SCREENS_PRIMARY_WIDTH], 1.0)
	_equal(event["Godot.version"], "own")
	_equal(event[Params.USER_PREFERENCE_COLOR_SCHEME], "own")
	_equal(event[Params.CALENDAR_HOUR_OF_DAY], 99.0)
	_check(not event.has(Params.SCREENS_PRIMARY_HEIGHT), "the rest of the group is not sent")


func test_collect_settings_and_earlier_events() -> void:
	DeviceEnvironment.display = FakeDisplay.new()
	var client := _client({"base_url": "http://127.0.0.1:1"})
	client.event("Stored")
	client.free()
	client = Client.new()
	add_child(client)
	client.event("Early")
	_check(client.initialize(_options(_all_collect_settings(false))), "initialize")
	await _flush(client)
	for group: Array in COLLECT_GROUPS.values():
		for key: String in group:
			_check(_find("Stored").has(key), "'%s' stays in stored events" % key)
			_check(not _find("Early").has(key), "'%s' is not added to buffered events" % key)
	client.free()


func test_export_checks() -> void:
	var keys := ["app_id", "namespace", "auto_initialize"]
	var before := keys.map(func(key: String) -> Variant: return Settings.value(key))
	_configure("APP", "com.example", true)
	_equal(ExportChecks.problems(false, false).size(), 0)
	_equal(ExportChecks.problems(true, true).size(), 0)
	_equal(ExportChecks.problems(true, false).size(), 1)
	_configure(" ", "", true)
	_equal(ExportChecks.problems(false, false).size(), 2)
	_configure("APP", "com example", true)
	_equal(ExportChecks.problems(false, false).size(), 1)
	# The game passes the values to initialize() itself.
	_configure("", "", false)
	_equal(ExportChecks.problems(false, false).size(), 0)
	_equal(ExportChecks.problems(true, false).size(), 1)
	for i in keys.size():
		ProjectSettings.set_setting(Settings.PREFIX + keys[i], before[i])


func _configure(app_id: String, namespace_text: String, auto_initialize: bool) -> void:
	ProjectSettings.set_setting(Settings.PREFIX + "app_id", app_id)
	ProjectSettings.set_setting(Settings.PREFIX + "namespace", namespace_text)
	ProjectSettings.set_setting(Settings.PREFIX + "auto_initialize", auto_initialize)


func _all_collect_settings(enabled: bool) -> Dictionary:
	var result := {}
	for setting: String in COLLECT_GROUPS:
		result[setting] = enabled
	return result


## Sends one event with a new client and returns it as the server received it.
func _probe(options: Dictionary = {}, parameters: Dictionary = {}) -> Dictionary:
	_server.requests.clear()
	var client := _client(options)
	client.event("Probe", parameters)
	await _flush(client)
	client.free()
	return _find("Probe")


func _missing_keys(from: Dictionary, other: Dictionary) -> Array:
	return _sorted(from.keys().filter(func(key: String) -> bool: return not other.has(key)))


func _sorted(values: Array) -> Array:
	var result := values.duplicate()
	result.sort()
	return result


func _options(overrides: Dictionary = {}) -> Dictionary:
	var options := {
		"app_id": "APP", "namespace": "test.ns", "base_url": "http://127.0.0.1:%d/" % _server.port,
		"default_user": "player-1", "test_mode": true, "storage_dir": _directory, "transmit_interval": 1000.0,
	}
	options.merge(overrides, true)
	return options


func _client(overrides: Dictionary = {}, time_offset: float = 0.0) -> Client:
	var client := Client.new()
	client.time_offset = time_offset
	add_child(client)
	_check(client.initialize(_options(overrides)), "initialize")
	return client


## The game is blocked while it sends events in the background, so the server needs a thread.
func _pause(client: Client) -> void:
	_server.start_thread()
	client.notification(NOTIFICATION_APPLICATION_PAUSED)
	_server.stop_thread()


func _flush(client: Client) -> void:
	client.flush()
	await client.events_sent
	# The client cannot be freed while it is still emitting the signal.
	await get_tree().process_frame


func _next_failure(client: Client) -> Array:
	var failure: Array = await client.events_failed
	await get_tree().process_frame
	return failure


func _find(type: String) -> Dictionary:
	for event: Dictionary in _server.events():
		if event["type"] == type:
			return event
	_check(false, "event '%s' was received" % type)
	return {}


func _write(file_name: String, text: String) -> void:
	FileAccess.open(_directory.path_join(file_name), FileAccess.WRITE).store_string(text)


func _remove_directory(path: String) -> void:
	for file_name in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file_name))
	DirAccess.remove_absolute(path)


func _equal(actual: Variant, expected: Variant) -> void:
	_check(typeof(actual) == typeof(expected) and actual == expected, "expected %s, got %s" % [expected, actual])


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAILED %s: %s" % [_current, message])


## Stands in for DisplayServer, which has no screen and no color scheme in headless mode.
class FakeDisplay:
	var calls := 0

	func is_dark_mode_supported() -> bool:
		calls += 1
		return true

	func is_dark_mode() -> bool:
		calls += 1
		return true

	func get_primary_screen() -> int:
		calls += 1
		return 0

	func screen_get_size(_screen: int) -> Vector2i:
		calls += 1
		return Vector2i(3000, 2000)

	func screen_get_scale(_screen: int) -> float:
		calls += 1
		return 2.0

	func get_screen_count() -> int:
		calls += 1
		return 2
