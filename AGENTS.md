# Sillage

iPhone app that writes Apple Health as files. Read `docs/format.md` first: programs depend on that format.

- The Xcode project is generated: edit `project.yml`, then `xcodegen generate`.
- `SillageKit` imports Foundation only and must build on Linux. All the logic of the files is there; `App/HealthReader.swift` only translates HealthKit.
- Every text of the views needs a French text in `Tools/strings.py`, which writes the catalogs. Commit them.
- The readable names of the measures: English in the table of `App/Export/MeasureNames.swift` (with their group), French in `Strings/measures.json` under `measure.<name>`. Show one with `MeasureNames.title(name)`. A new measure needs both.
- The phrases of Siri are in `App/Intents/AppShortcuts.xcstrings`, written by hand: iOS reads them only from that catalog. Keep it in step with `SillageShortcuts`.
- The same data must give the same bytes: no export date, no random value in a file.
- Never delete or empty a file because HealthKit answered nothing. Without permission, or while the phone is locked, it also answers nothing.
- No third-party package, no network call.
- This repository is public: no personal data, team ID, device ID or real health data, in code, tests, pictures or commits.
