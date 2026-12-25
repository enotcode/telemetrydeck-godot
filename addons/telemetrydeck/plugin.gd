@tool
extends EditorPlugin
## Registers the TelemetryDeck autoload and its project settings.

const AUTOLOAD_NAME := "TelemetryDeck"
const AUTOLOAD_PATH := "res://addons/telemetrydeck/telemetry_deck.gd"
const Settings := preload("res://addons/telemetrydeck/internal/settings.gd")
const ExportPlugin := preload("res://addons/telemetrydeck/internal/export_plugin.gd")

var _export_plugin: ExportPlugin


func _enter_tree() -> void:
	Settings.register()
	_export_plugin = ExportPlugin.new()
	add_export_plugin(_export_plugin)


func _exit_tree() -> void:
	remove_export_plugin(_export_plugin)


func _enable_plugin() -> void:
	add_autoload_singleton(AUTOLOAD_NAME, AUTOLOAD_PATH)


func _disable_plugin() -> void:
	remove_autoload_singleton(AUTOLOAD_NAME)
