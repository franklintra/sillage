# Sillage

Sillage is an iPhone app for your Apple Health data. It shows your measures, your workouts and your training. It makes reports and tables on demand. It also writes every workout and every day as files in iCloud Drive. New data follows on its own, also when the app is closed.

It is free and open source. It has no server, no account and no analytics. Only the maps of your routes load from the network, from Apple.

*Sillage* is French for the trail that a boat leaves on the water.

## What it does

- **Overview**: a card for each main measure (steps, sleep, resting heart rate, weight and others) with its newest value, its average and its trend. A tap opens years of it, by day, week or month.
- **Training**: the load of each day, your fitness, fatigue and form, the time per week and per sport, and your years compared.
- **Workouts**: the list by month with search and filters. Each workout has its route coloured by speed, its charts, heart rate zones, splits and laps.
- **Export**: a PDF report with charts, or Excel, CSV, JSON, Markdown, GPX, TCX and FIT files. You choose the period, the step (from every reading to years) and the measures, and you can keep your choices as a preset. [docs/exports.md](docs/exports.md) describes the files.
- **Sync**: the files below, always up to date, in the folder Sillage of your iCloud Drive or in another folder that you choose. In iCloud Drive, they do not stay on the phone.
- **Shortcuts and Siri**: export your health data, export the last workout, or sync now.
- **Widgets**: a measure, the last workout, and your form.

The app is in English and in French. The units are metric.

## What the sync writes

- `Workouts/2026-06-01-080000-Running-Apple Watch.fit`: one record a second with the heart rate, route, altitude, distance, speed, cadence, power and running form, then the laps, the pool lengths with their strokes, and the totals. Programs that read Garmin files read it.
- `Metrics/2026-06-01.json`: about 110 measures, sleep stages, symptoms and events of that day, in the layout of the daily files of Health Auto Export. State of mind and the events of the cycle are there too.
- `ECG/2026-06-01-090000.json`: an electrocardiogram with its curve.

[docs/format.md](docs/format.md) describes them.

## What is different

- **It makes nothing up.** When a sensor stops, the file has a hole. A reading is held for 15 seconds at most.
- **It does not mix devices.** A workout holds only the readings of the app that recorded it.
- **Steps count once.** An iPhone and a Watch that count the same steps do not add up. Apple Health adds the steps that WHOOP writes once for a whole day to those of the iPhone: Sillage leaves them out.
- **It writes only what changed.** The same data always gives the same bytes, so your sync and your backups stay quiet.

## What it does not do

- It uploads nothing to Strava, Garmin Connect or any other service. Export a workout as FIT, then give the file to the other app with the share sheet.
- It does not export medications or clinical records.
- It does not change Apple Health: it only reads.
- The widgets cannot read the settings of the app. If you changed your heart rates for the zones, enter them in the settings of the Form widget too.
- An export that you start by hand stops when the app stays in the background. Keep the app open until it ends.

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
5. In the app, allow Apple Health.

The folder Sillage in iCloud Drive needs the container `iCloud.<your identifier>` and a paid Apple developer account. Xcode makes the container when it signs the app. With a free account, remove the three iCloud keys from `Entitlements/Sillage.entitlements`, then tap **Folder** in the app and choose a folder.

The first export reads your whole history. Keep the app open, or let it go on while the iPhone charges.

## In the background

Apple Health wakes the app when a workout is saved, and about once an hour for sleep, steps and the like. If the iPhone is locked at that moment, Apple Health is closed: the app tries again later, and at the latest when you open it. Do not swipe the app away in the app switcher, because iOS then stops waking it.

## Tests

- `swift test --package-path SillageKit` checks the file builder, on Linux too.
- `Tools/check-files.py` and `Tools/check-reports.py` read made-up files back with programs that are not ours (the Garmin SDK, fitparse, openpyxl, gpxpy) and compare the numbers.
- The workflow puts made-up data in the HealthKit of a simulator and lets the app sync it and export it in each format. `Tools/check-simulator.py` then checks the files. The workflow also keeps a picture of each screen and of each page of the PDF.

## License

MIT
