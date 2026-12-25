@tool
extends EditorExportPlugin
## Warns about configuration mistakes when the game is exported.

const ExportChecks := preload("export_checks.gd")


func _get_name() -> String:
	return "TelemetryDeck"


func _export_begin(features: PackedStringArray, _is_debug: bool, _path: String, _flags: int) -> void:
	var is_android := features.has("android")
	var internet := is_android and bool(get_option("permissions/internet"))
	for problem in ExportChecks.problems(is_android, internet):
		push_warning("TelemetryDeck: " + problem)
