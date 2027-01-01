// Writes made-up workouts as FIT files and one day of made-up measures, for Tools/check-files.py.
// Usage: sillage-samples FOLDER
import Foundation
import SillageKit

let folder = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "samples")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for workout in Samples.all {
    try WorkoutFile(workout).data().write(to: folder.appendingPathComponent(workout.fileName))
}
try Samples.day.encoded().write(to: folder.appendingPathComponent("2026-06-01.json"))
