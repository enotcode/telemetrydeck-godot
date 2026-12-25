# TelemetryDeck SDK for Godot

Privacy-first analytics for Godot games. Sends events to [TelemetryDeck](https://telemetrydeck.com) or a compatible server.

- Pure GDScript, no native libraries
- Events are queued on disk, sent in batches and retried when the player is offline
- Sessions, retention, device and game version are added to every event automatically
- Only a hash of the user identifier leaves the device

Requires Godot 4.3 or newer.

## Installation

1. Download the plugin from the [Godot Asset Store](https://store.godotengine.org/asset/enotcode/telemetrydeck/) or this [repository](https://github.com/enotcode/telemetrydeck-godot), and copy `addons/telemetrydeck` into the `addons` folder of your project.
2. Enable **TelemetryDeck** in _Project > Project Settings > Plugins_.
3. Set **App ID** and **Namespace** in _Project > Project Settings > General > TelemetryDeck > Config_. The app ID is in your [TelemetryDeck dashboard](https://dashboard.telemetrydeck.com/), the namespace of your organization is on its [namespace page](https://dashboard.telemetrydeck.com/namespace). Copy it exactly, for example `com.example`.

**Android:** also enable the `INTERNET` permission in the export preset.

When you export the game, the plugin prints a warning if this permission, the App ID or the namespace is missing. The last two are not checked if **Auto Initialize** is off.

## Sending events

```gdscript
TelemetryDeck.event("Level.started")
TelemetryDeck.event("Level.completed", {"Level.number": 3, "Level.perfect": true})
TelemetryDeck.event("Level.completed", {"Level.number": 3}, 42.5) # with a float value
```

Names may only contain `A-Z`, `a-z`, digits, `.`, `_` and `-`; other characters are replaced with `_`. Parameter values can be strings, numbers and booleans. Debug builds print a warning for names that are reserved or not allowed.

Events are sent at most every 10 seconds, in batches of up to 100. `TelemetryDeck.flush()` sends them right away.

On Android and iOS, waiting events are also sent when the game goes to the background. This can take up to 3 seconds, during which the game is blocked. Events that your game sends in response to `NOTIFICATION_APPLICATION_PAUSED` come too late for this: use `NOTIFICATION_APPLICATION_FOCUS_OUT` instead.

### Events do not show up?

- **Test Mode:** events from debug builds, including games started from the editor, are only visible if Test Mode is turned on in the dashboard.
- **Namespace:** the server also accepts events for a namespace that does not exist, so a typo causes no error. Compare the setting with the [namespace page](https://dashboard.telemetrydeck.com/namespace).
- **Processing time:** without a paid plan, TelemetryDeck can take up to a day to process new events. The namespace page shows how many are waiting.
- Turn on **Debug Logging** to see what the SDK sends.

### Durations

```gdscript
TelemetryDeck.start_duration_event("Level.completed")
# ...
TelemetryDeck.stop_and_send_duration_event("Level.completed", {"Level.number": 3})
```

Running durations are stored, so you can stop them after the game was closed and started again. Time in the background, or while the game is closed, is not counted unless you pass `true` as the third argument of `start_duration_event`. A duration runs until you stop or cancel it, or turn analytics off.

### Navigation and errors

```gdscript
TelemetryDeck.navigation_path_changed("MainMenu")
TelemetryDeck.error_occurred("save-failed", TelemetryDeck.ERROR_CATEGORY_APP_STATE, "Disk full")
```

### Predefined names

`TelemetryDeck.Events` and `TelemetryDeck.Params` contain the names that TelemetryDeck defines:

```gdscript
TelemetryDeck.event(TelemetryDeck.Events.ACTIVATION_ONBOARDING_COMPLETED)
```

## Users

By default, players are identified by a random identifier stored on the device. To recognize a player across devices, set your own:

```gdscript
TelemetryDeck.set_user_identifier(account_id)
```

The identifier is hashed with SHA-256, using the optional **Salt** setting, before it is stored or sent. With the same salt, the result is the same as in the other TelemetryDeck SDKs. A random string of 64 characters is a good salt. Do not change it later, or all players will look new. The salt is part of the exported game, so it is not a secret.

## Privacy

Besides your own parameters, every event contains:

- the hashed user identifier and a random session identifier
- the time of the event, the time zone and calendar values such as the day of the week
- the device model, operating system, processor architecture, screen size and number of screens
- the language, region and dark mode setting
- the game version, Godot version, rendering method, SDK version and whether it is a debug build
- the date of the first session, the number of sessions and days played, and session lengths

You can turn off some of these parameters in the project settings or in `initialize()`. They are then not collected at all:

| Setting | Key | Parameters |
|---|---|---|
| Collect Screen | `collect_screen` | Screen size, resolution and scale, number of screens |
| Collect Color Scheme | `collect_color_scheme` | Dark mode setting |
| Collect Calendar | `collect_calendar` | Calendar values, such as the day of the week and the hour. The time of the event and the time zone are still sent |
| Collect Engine | `collect_engine` | Godot version and rendering method |

- Parameters that your game sets itself are always sent, even if they belong to a group that is turned off.
- The settings also apply to events recorded before `initialize()`.
- Events that are already stored on the device are not changed. After an update that turns off a group, events left over from the previous version are still sent with these parameters.

Do not put personal data into event names, parameters or error messages: they are sent as they are. Unsent events, session history and running durations with their parameters are stored unencrypted in `user://telemetrydeck`.

You are responsible for the privacy policy, the store privacy forms and any consent your game needs.

## Asking for consent

Turn off **Auto Initialize** in the settings and start the SDK once the player has agreed:

```gdscript
func _ready() -> void:
    TelemetryDeck.set_analytics_disabled(not settings.analytics_allowed)
    TelemetryDeck.initialize()

func _on_analytics_toggled(allowed: bool) -> void:
    TelemetryDeck.set_analytics_disabled(not allowed)
```

While analytics is disabled, nothing is recorded, and events that were not sent yet are deleted. The SDK does not store this choice, so save it with your own settings.

## Settings

| Setting | Default | |
|---|---|---|
| App ID | | Required |
| Namespace | | Required |
| Base URL | `https://nom.telemetrydeck.com` | Change it to use your own server. Redirects are not followed |
| Salt | | Added to user identifiers before hashing |
| Test Mode | Auto | Auto marks events from debug builds as test events |
| Auto Initialize | On | Start with the game |
| Send Session Started | On | Send `TelemetryDeck.Session.started` |
| Debug Logging | Off | Print what the SDK is doing |
| Collect Screen | On | Add the screen size and number of screens to events, see [Privacy](#privacy) |
| Collect Color Scheme | On | Add the dark mode setting |
| Collect Calendar | On | Add calendar values such as the day of the week |
| Collect Engine | On | Add the Godot version and rendering method |

`initialize()` accepts the same settings and a few more as a dictionary:

```gdscript
TelemetryDeck.initialize({
    "app_id": "...",
    "namespace": "...",
    "default_parameters": {"Game.edition": "demo"},
})
```

The other keys are `default_user`, `event_prefix`, `parameter_prefix`, `transmit_interval` and `storage_dir`.

## Good to know

- **Sessions** end after the game was in the background, or closed, for more than 5 minutes. Only Android and iOS have a background: on desktop, a game that lost focus or was minimized is still being played. On the web, every page load starts a new session.
- **Offline:** up to 10,000 events are kept; after that, the oldest are dropped.
- **Duplicates:** if the game is closed while a batch is being sent, that batch is sent again on the next start.
- **Several instances** of the game on one device share the same files and can lose or repeat events.
- **Web:** the server must allow cross-origin requests. TelemetryDeck's server does; if you use your own, enable CORS for `POST` with the `Content-Type` header.

Not included yet: heartbeat events, helpers for purchases and other presets, accessibility parameters, build number and bundle identifier, sizes of secondary screens, and a mode without local storage.

## Development

Open the repository in Godot to run the example. Run the tests with:

```sh
godot --headless --path . --import
godot --headless --path . res://tests/test_runner.tscn
```

The tests print warnings and errors on purpose. The last line shows the result.

`README.md` and `LICENSE` exist twice, because the Godot Asset Library only installs the `addons` folder. Edit the files in the root of the repository, then copy them to `addons/telemetrydeck`.

Please report bugs and suggest changes in the issues of the repository.

## Disclaimer

This is a community project and is not affiliated with [TelemetryDeck](https://github.com/TelemetryDeck).

## License

[MIT](LICENSE)
