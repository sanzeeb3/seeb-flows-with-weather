# Seeb Flows With Weather

Your Mac desktop follows the weather outside. When it rains outside, your desktop gets rain, darker clouds and the sound of rain.

Seeb Flows With Weather is a menu-bar app. It draws a transparent animated layer above your wallpaper and below your desktop icons, on every display and every Space.

## Features

- **Live weather** from [Open-Meteo](https://open-meteo.com), which is free and needs no API key. It uses your location, or a city you type in.
- **Nine scenes**: clear, partly cloudy, cloudy, fog, drizzle, rain, heavy rain, snow and thunderstorm.
- **Wind**: rain slants, snow drifts and clouds move with the real wind speed and direction.
- **Day and night**: the colours change after dark, and clear nights show twinkling stars.
- **Ambient sound**: rain, wind and thunder are generated in code, so the app ships no audio files. Thunder follows each lightning flash.
- **Preview mode**: show any weather you like, for example rain on a sunny day to help you focus.
- **Saves battery**: animation stops when windows cover the desktop. By default it also pauses on battery power and in Low Power Mode.

## Requirements

macOS 13 Ventura or later.

## Build and run

```bash
scripts/build-app.sh            # builds "build/Seeb Flows With Weather.app"
open "build/Seeb Flows With Weather.app"
```

To build a specific version, pass it as an argument: `scripts/build-app.sh 0.2.0`.

The build needs only the Swift toolchain, and the Command Line Tools are enough. You don't need to install Xcode.

Releases are signed ad hoc, not notarised. The first time you open a downloaded copy, right-click the app and choose **Open**.

## Releases

Push a `vX.Y.Z` tag. GitHub Actions then builds the app and attaches a zip to a GitHub release.

## Project layout

| File | Purpose |
| --- | --- |
| `App.swift` | App entry point and menu-bar item |
| `AppState.swift` | Settings, refresh schedule, and sends changes to the scenes and audio |
| `WeatherService.swift` | Open-Meteo weather and city lookup |
| `LocationProvider.swift` | One-time CoreLocation lookup with a timeout |
| `DesktopWindowController.swift` | One click-through window per display at desktop level, plus shared lightning timing |
| `WeatherScene.swift` | SpriteKit scene: tint, clouds, fog, stars, rain, snow, lightning |
| `Textures.swift` | Textures drawn in code (raindrop, snowflake, cloud, sun glow) |
| `AmbientAudio.swift` | Synthesised rain, wind and thunder using AVAudioEngine |
| `PowerMonitor.swift` | Detects battery power and Low Power Mode |
