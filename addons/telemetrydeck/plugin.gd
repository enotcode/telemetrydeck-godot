@tool
extends EditorPlugin
## Registers the TelemetryDeck autoload and its project settings.

const AUTOLOAD_NAME := "TelemetryDeck"
const AUTOLOAD_PATH := "res://addons/telemetrydeck/telemetry_deck.gd"
const Settings := preload("res://addons/telemetrydeck/internal/settings.gd")


func _enter_tree() -> void:
	Settings.register()


func _enable_plugin() -> void:
	add_autoload_singleton(AUTOLOAD_NAME, AUTOLOAD_PATH)


func _disable_plugin() -> void:
	remove_autoload_singleton(AUTOLOAD_NAME)
