# Sillage

Sillage is an iPhone app that writes your Apple Health data as files, in a folder you choose. Each workout becomes a FIT file, and each day of measures becomes a JSON file. New data follows on its own, also when the app is closed. In iCloud Drive, the files do not stay on the phone.

It is free and open source. It has no server, no account and no analytics, and it makes no network call.

*Sillage* is French for the trail that a boat leaves on the water.

## What it writes

- `Workouts/2026-06-01-080000-Running-Apple Watch.fit`: one record a second with the heart rate, route, altitude, distance, speed, cadence, power and running form, then the laps, the pool lengths with their strokes, and the totals. Programs that read Garmin files read it.
- `Metrics/2026-06-01.json`: about 110 measures, sleep stages, symptoms and events of that day, in the layout of the daily files of Health Auto Export.

[docs/format.md](docs/format.md) describes both.

## What is different

- **It makes nothing up.** When a sensor stops, the file has a hole. A reading is held for 15 seconds at most.
- **It does not mix devices.** A workout holds only the readings of the app that recorded it.
- **Steps count once.** An iPhone and a Watch that count the same steps do not add up: the sums are those of Apple Health.
- **It writes only what changed.** The same data always gives the same bytes, so your sync and your backups stay quiet.

It does not export ECGs, medications, state of mind or clinical records.

## Install it on your iPhone

Sillage is not on the App Store. You build it yourself. You need a Mac with Xcode 26 or later, and an iPhone with iOS 26 or later.

1. Install [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`.
2. Clone the repository.
3. Create the file `Config/Local.xcconfig` with an identifier of your own and your team ID. Git ignores this file.

   ```
   APP_BUNDLE_ID = com.example.sillage
   DEVELOPMENT_TEAM = ABCDE12345
   ```
4. Run `xcodegen generate`, then `open Sillage.xcodeproj`, and run it on your iPhone.
5. In the app, allow Apple Health, then tap **Folder** and choose a folder.

The first export reads your whole history. Keep the app open, or let it go on while the iPhone charges.

## In the background

Apple Health wakes the app when a workout is saved, and about once an hour for sleep, steps and the like. If the iPhone is locked at that moment, Apple Health is closed: the app tries again later, and at the latest when you open it. Do not swipe the app away in the app switcher, because iOS then stops waking it.

## Tests

- `swift test --package-path SillageKit` checks the file builder, on Linux too.
- `Tools/check-files.py` reads made-up files back with the Garmin SDK and with fitparse, and compares every number.
- The workflow puts made-up workouts in the HealthKit of a simulator, lets the app export them, and checks the files.

## License

MIT
