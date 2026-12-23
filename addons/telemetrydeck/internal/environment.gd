extends RefCounted
## Collects the default parameters that describe the device, the game and the current time.

const Params := preload("../params.gd")

const SDK_NAME := "GodotSDK"
const SDK_VERSION := "0.1.1"

const WEB_HOSTS := {
	"web_android": "Android",
	"web_ios": "iOS",
	"web_linuxbsd": "Linux",
	"web_macos": "macOS",
	"web_windows": "Windows",
}

## Replaced in tests, because there is no screen in headless mode.
static var display: Object = DisplayServer


## Parameters that do not change while the game is running.
## [param config] contains the [code]collect_*[/code] settings.
static func static_parameters(config: Dictionary) -> Dictionary:
	var debug := OS.is_debug_build()
	var result := {
		Params.SDK_NAME: SDK_NAME,
		Params.SDK_VERSION: SDK_VERSION,
		Params.SDK_NAME_AND_VERSION: "%s %s" % [SDK_NAME, SDK_VERSION],
		Params.SDK_BUILD_TYPE: "debug" if debug else "release",
		Params.RUN_CONTEXT_IS_DEBUG: "true" if debug else "false",
		Params.DEVICE_ARCHITECTURE: Engine.get_architecture_name(),
		Params.DEVICE_TIME_ZONE: time_zone(_utc_offset_minutes()),
	}
	if config["collect_engine"]:
		result.merge(_engine())
	var app_version := str(ProjectSettings.get_setting("application/config/version", ""))
	if not app_version.is_empty():
		result[Params.APP_INFO_VERSION] = app_version
	var model := OS.get_model_name()
	if not model.is_empty() and model != "GenericDevice":
		result[Params.DEVICE_MODEL_NAME] = model
	result.merge(_system())
	return result


## Parameters that can change at any time, such as the language of the game.
## [param config] contains the [code]collect_*[/code] settings.
static func dynamic_parameters(unix_time: float, config: Dictionary) -> Dictionary:
	var result := _locale()
	if config["collect_screen"]:
		result.merge(_screen())
	if config["collect_color_scheme"]:
		result.merge(_color_scheme())
	if config["collect_calendar"]:
		result.merge(calendar(unix_time + _utc_offset_minutes() * 60.0))
	return result


## Weeks start on Sunday and week 1 contains January 1.
static func calendar(local_unix_time: float) -> Dictionary:
	var date := Time.get_datetime_dict_from_unix_time(int(local_unix_time))
	var year: int = date["year"]
	var january_first := Time.get_datetime_dict_from_unix_time(_unix_midnight(year))
	@warning_ignore("integer_division")
	var day_of_year := (int(local_unix_time) - _unix_midnight(year)) / 86400 + 1
	@warning_ignore("integer_division")
	var days_in_year := (_unix_midnight(year + 1) - _unix_midnight(year)) / 86400
	var weekday: int = date["weekday"]
	@warning_ignore("integer_division")
	var week := (day_of_year - 1 + int(january_first["weekday"])) / 7 + 1
	if day_of_year + (6 - weekday) > days_in_year:
		week = 1
	@warning_ignore("integer_division")
	var quarter := (int(date["month"]) - 1) / 3 + 1
	return {
		Params.CALENDAR_DAY_OF_MONTH: date["day"],
		Params.CALENDAR_DAY_OF_WEEK: 7 if weekday == 0 else weekday,
		Params.CALENDAR_DAY_OF_YEAR: day_of_year,
		Params.CALENDAR_WEEK_OF_YEAR: week,
		Params.CALENDAR_IS_WEEKEND: weekday == 0 or weekday == 6,
		Params.CALENDAR_MONTH_OF_YEAR: date["month"],
		Params.CALENDAR_QUARTER_OF_YEAR: quarter,
		Params.CALENDAR_HOUR_OF_DAY: date["hour"] + 1,
	}


static func time_zone(offset_minutes: int) -> String:
	var minutes := absi(offset_minutes)
	var sign_text := "+" if offset_minutes >= 0 else "-"
	@warning_ignore("integer_division")
	var text := "UTC%s%d" % [sign_text, minutes / 60]
	return text if minutes % 60 == 0 else "%s:%02d" % [text, minutes % 60]


static func _unix_midnight(year: int) -> int:
	return Time.get_unix_time_from_datetime_dict({"year": year, "month": 1, "day": 1})


static func _utc_offset_minutes() -> int:
	return int(Time.get_time_zone_from_system()["bias"])


static func _engine() -> Dictionary:
	var version := Engine.get_version_info()
	return {
		"Godot.version": "%d.%d.%d" % [version["major"], version["minor"], version["patch"]],
		"Godot.renderingMethod": str(ProjectSettings.get_setting_with_override("rendering/renderer/rendering_method")),
	}


static func _system() -> Dictionary:
	var platform := OS.get_name()
	if platform == "Web":
		var host := "Unknown"
		for feature: String in WEB_HOSTS:
			if OS.has_feature(feature):
				host = WEB_HOSTS[feature]
		return {Params.DEVICE_PLATFORM: platform, Params.DEVICE_OPERATING_SYSTEM: host}

	var result := {Params.DEVICE_PLATFORM: platform, Params.DEVICE_OPERATING_SYSTEM: platform}
	var version := OS.get_version()
	if platform == "Android":
		# get_version() returns the API level here. The alias starts with the release, e.g. "15 (SDK 35 ...)".
		if not OS.has_method("get_version_alias"):
			return result
		version = str(OS.call("get_version_alias")).get_slice(" ", 0)
	var parts := version.split(".")
	if version.is_empty() or not parts[0].is_valid_int():
		return result
	var minor := parts[1] if parts.size() > 1 and parts[1].is_valid_int() else "0"
	result[Params.DEVICE_SYSTEM_VERSION] = "%s %s" % [platform, version]
	result[Params.DEVICE_SYSTEM_MAJOR_VERSION] = "%s %s" % [platform, parts[0]]
	result[Params.DEVICE_SYSTEM_MAJOR_MINOR_VERSION] = "%s %s.%s" % [platform, parts[0], minor]
	return result


static func _locale() -> Dictionary:
	var locale := OS.get_locale()
	var result := {
		Params.RUN_CONTEXT_LOCALE: locale,
		Params.RUN_CONTEXT_LANGUAGE: TranslationServer.get_locale().get_slice("_", 0),
		Params.USER_PREFERENCE_LANGUAGE: OS.get_locale_language(),
	}
	# language_Script_COUNTRY_VARIANT, where only the language is always present.
	for part in locale.get_slice("@", 0).split("_").slice(1):
		if part.length() == 2 and part == part.to_upper():
			result[Params.USER_PREFERENCE_REGION] = part
			break
	return result


static func _screen() -> Dictionary:
	var primary: int = display.get_primary_screen()
	var size: Vector2i = display.screen_get_size(primary)
	if size.x <= 0 or size.y <= 0:
		return {}
	var scale := maxf(display.screen_get_scale(primary), 0.01)
	return {
		Params.SCREENS_PRIMARY_WIDTH: size.x,
		Params.SCREENS_PRIMARY_HEIGHT: size.y,
		Params.SCREENS_PRIMARY_RESOLUTION: "%d,%d" % [size.x, size.y],
		Params.SCREENS_ALL_COUNT: display.get_screen_count(),
		Params.DEVICE_SCREEN_RESOLUTION_WIDTH: "%.1f" % (size.x / scale),
		Params.DEVICE_SCREEN_RESOLUTION_HEIGHT: "%.1f" % (size.y / scale),
		Params.DEVICE_SCREEN_SCALE_FACTOR: "%.1f" % scale,
	}


static func _color_scheme() -> Dictionary:
	if not display.is_dark_mode_supported():
		return {}
	return {Params.USER_PREFERENCE_COLOR_SCHEME: "Dark" if display.is_dark_mode() else "Light"}
