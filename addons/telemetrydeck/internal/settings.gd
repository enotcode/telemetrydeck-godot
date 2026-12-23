@tool
extends RefCounted
## Project settings used by the SDK, and their defaults.

const PREFIX := "telemetrydeck/config/"

enum TestMode { AUTO, ON, OFF }

const DEFINITIONS: Array[Dictionary] = [
	{"key": "app_id", "default": "", "type": TYPE_STRING},
	{"key": "namespace", "default": "", "type": TYPE_STRING},
	{"key": "base_url", "default": "https://nom.telemetrydeck.com", "type": TYPE_STRING},
	{"key": "salt", "default": "", "type": TYPE_STRING},
	{
		"key": "test_mode",
		"default": TestMode.AUTO,
		"type": TYPE_INT,
		"hint": PROPERTY_HINT_ENUM,
		"hint_string": "Auto (debug builds),On,Off",
	},
	{"key": "auto_initialize", "default": true, "type": TYPE_BOOL},
	{"key": "send_session_started", "default": true, "type": TYPE_BOOL},
	{"key": "debug_logging", "default": false, "type": TYPE_BOOL},
	{"key": "collect_screen", "default": true, "type": TYPE_BOOL},
	{"key": "collect_color_scheme", "default": true, "type": TYPE_BOOL},
	{"key": "collect_calendar", "default": true, "type": TYPE_BOOL},
	{"key": "collect_engine", "default": true, "type": TYPE_BOOL},
]


## Makes the settings visible in Project Settings. Only called in the editor.
static func register() -> void:
	for definition in DEFINITIONS:
		var path: String = PREFIX + definition["key"]
		if not ProjectSettings.has_setting(path):
			ProjectSettings.set_setting(path, definition["default"])
		ProjectSettings.set_initial_value(path, definition["default"])
		ProjectSettings.set_as_basic(path, true)
		ProjectSettings.add_property_info({
			"name": path,
			"type": definition["type"],
			"hint": definition.get("hint", PROPERTY_HINT_NONE),
			"hint_string": definition.get("hint_string", ""),
		})


## Settings left at their default are not stored in project.godot, so the default is applied here.
static func value(key: String) -> Variant:
	for definition in DEFINITIONS:
		if definition["key"] == key:
			return ProjectSettings.get_setting(PREFIX + key, definition["default"])
	return null
