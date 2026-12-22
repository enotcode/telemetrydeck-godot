extends VBoxContainer
## Set your app ID and namespace in Project Settings > TelemetryDeck > Config before running this.

var _status := Label.new()
var _last_result := "nothing sent yet"
var _clicks := 0


func _ready() -> void:
	_add_button("Send event", func() -> void:
		_clicks += 1
		TelemetryDeck.event("Example.buttonPressed", {"Example.clicks": _clicks}))
	_add_button("Start level", func() -> void: TelemetryDeck.start_duration_event("Example.levelCompleted"))
	_add_button("Finish level", func() -> void:
		TelemetryDeck.stop_and_send_duration_event("Example.levelCompleted", {"Example.level": 1}))
	_add_button("Send now", TelemetryDeck.flush)

	var consent := CheckButton.new()
	consent.text = "Allow analytics"
	consent.button_pressed = not TelemetryDeck.is_analytics_disabled()
	consent.toggled.connect(func(allowed: bool) -> void: TelemetryDeck.set_analytics_disabled(not allowed))
	add_child(consent)
	add_child(_status)

	TelemetryDeck.events_sent.connect(func(count: int) -> void: _last_result = "sent %d events" % count)
	TelemetryDeck.events_failed.connect(func(count: int, reason: String, _will_retry: bool) -> void:
		_last_result = "%d events failed: %s" % [count, reason])


func _process(_delta: float) -> void:
	_status.text = "Initialized: %s\nPending events: %d\nLast result: %s" % [
		TelemetryDeck.is_initialized(), TelemetryDeck.get_pending_count(), _last_result
	]


func _add_button(text: String, action: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.pressed.connect(action)
	add_child(button)
