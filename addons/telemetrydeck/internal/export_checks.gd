extends RefCounted
## Finds mistakes that would leave an exported game without analytics.

const Ingest := preload("ingest.gd")
const Settings := preload("settings.gd")


## [param internet_permission] only matters on Android.
static func problems(is_android: bool, internet_permission: bool) -> PackedStringArray:
	var result: PackedStringArray = []
	if is_android and not internet_permission:
		result.append("The INTERNET permission is off in the Android export preset, so no events can be sent.")
	# Without Auto Initialize, the game may pass these to initialize() instead.
	if not Settings.value("auto_initialize"):
		return result
	if str(Settings.value("app_id")).strip_edges().is_empty():
		result.append("App ID is not set in Project Settings > TelemetryDeck > Config.")
	var namespace_text := str(Settings.value("namespace")).strip_edges()
	if namespace_text.is_empty():
		result.append("Namespace is not set in Project Settings > TelemetryDeck > Config.")
	elif not Ingest.is_valid_identifier(namespace_text):
		result.append("Namespace '%s' may only contain letters, digits, '.', '_' and '-'." % namespace_text)
	return result
