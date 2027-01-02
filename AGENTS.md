# Sillage

iPhone app that shows Apple Health and writes it as files. Read `docs/format.md` (the sync) and `docs/exports.md` (the exports) first: programs depend on these formats.

- The Xcode project is generated: edit `project.yml`, then `xcodegen generate`.
- `SillageKit` imports Foundation only and must build on Linux. All the logic of the files is there; `App/HealthReader.swift` only translates HealthKit.
- Every text of the views needs a French text in `Strings/*.json`. `Tools/strings.py` writes the catalogs from them. Commit both.
- The readable names of the measures: English in the table of `App/Export/MeasureNames.swift` (with their group), French in `Strings/measures.json` under `measure.<name>`. Show one with `MeasureNames.title(name)`. A new measure needs both.
- The phrases of Siri are in `App/Intents/AppShortcuts.xcstrings`, written by hand: iOS reads them only from that catalog. Keep it in step with `SillageShortcuts`.
- The same data must give the same bytes: no export date, no random value in a file.
- Never delete or empty a file because HealthKit answered nothing. Without permission, or while the phone is locked, it also answers nothing.
- `Shared/` is built into the app and into the widgets. A night has one rule (`SleepTime`), the heart rate of a workout too (`WorkoutHeart`), and the heart rates of the person have one place (`HeartSettings`), steps and other counts of the iPhone are summed through `PhoneCounts`, so that a screen, a widget and an export show the same number.
- No third-party package, no network call. Only MapKit loads its maps from Apple.
- This repository is public: no personal data, team ID, device ID or real health data, in code, tests, pictures or commits.
