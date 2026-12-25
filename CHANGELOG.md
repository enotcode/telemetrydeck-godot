# Changelog

## Unreleased

- Fixed: a full disk could damage the stored events and the identifier of the player.
- Fixed: a damaged event in the stored queue could make the server reject up to 100 others.
- Fixed: after a crash, turning analytics off could leave a file with unsent events on the device.
- On Android and iOS, waiting events are sent when the game goes to the background, instead of on the next start.
- Running duration events survive a restart of the game. The time while it is closed is not counted, unless the duration includes background time.
- Exporting the game prints a warning if the App ID or namespace is missing, or the `INTERNET` permission is off on Android.

## 0.1.1

- New settings to turn off automatic parameters: Collect Screen, Collect Color Scheme, Collect Calendar and Collect Engine. All are on by default, so nothing changes for existing games.

## 0.1.0

- First version: events, sessions, retention parameters, durations, navigation and error presets.
- Uses the TelemetryDeck ingest API v3.
