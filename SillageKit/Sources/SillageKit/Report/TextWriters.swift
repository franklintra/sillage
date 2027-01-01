import Foundation

enum CSVWriter {
    /// RFC 4180, with the mark that tells Excel that the accents are UTF-8.
    static func data(_ table: Table) -> Data {
        var csv = ByteWriter()
        csv.raw([0xEF, 0xBB, 0xBF])
        line(table.headers.map(Cell.text), &csv)
        for index in 0..<table.count { line(table.row(index), &csv) }
        return csv.data
    }

    private static func line(_ cells: [Cell], _ csv: inout ByteWriter) {
        for (index, cell) in cells.enumerated() {
            if index > 0 { csv.byte(0x2C) }
            switch cell {
            case .empty: break
            case .text(let text): csv.raw(field(text))
            case .number(let number): csv.number(number)
            case .day(let local): csv.day(local)
            case .time(let local):
                csv.day(local)
                csv.byte(0x20)
                csv.clock(local)
            case .duration(let time): csv.duration(time)
            }
        }
        csv.raw("\r\n")
    }

    static func field(_ text: String) -> String {
        // A spreadsheet runs a text that starts like a formula. The apostrophe tells it not to.
        let guarded = text.unicodeScalars.first.map { "=+-@\t\r\n".unicodeScalars.contains($0) } == true ? "'" + text : text
        let special = guarded.unicodeScalars.contains { "\",\r\n".unicodeScalars.contains($0) }
        return special ? "\"" + guarded.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : guarded
    }
}

enum MarkdownWriter {
    /// More lines than this are not read by anyone: the measure then has one line a day.
    static let longest = 200

    static func data(_ tables: ReportTables) -> Data {
        var text = ByteWriter()
        text.raw("# \(escaped(tables.title))\n\n\(tables.translate("Period")): ")
        text.day(tables.firstDay)
        text.raw(" – ")
        text.day(tables.lastDay)
        text.raw("\n")
        if !tables.measures.isEmpty { section(tables.summary(), nil, &text) }
        if !tables.workouts.isEmpty { section(tables.workoutTable(), nil, &text) }
        for measure in tables.measures {
            if tables.isWide || measure.points.count <= longest {
                section(tables.table(of: measure), nil, &text)
            } else {
                section(tables.dailyTable(of: measure), tables.translate("One line a day. The other formats have every value."), &text)
            }
        }
        return text.data
    }

    private static func section(_ table: Table, _ note: String?, _ text: inout ByteWriter) {
        let rows = (0..<table.count).map(table.row)
        // A column that no line fills only makes the table harder to read.
        let columns = table.headers.indices.filter { column in
            rows.contains { if case .empty = $0[column] { false } else { true } }
        }
        text.raw("\n## \(escaped(table.name))\n\n")
        if let note { text.raw("\(note)\n\n") }
        text.raw("| " + columns.map { escaped(table.headers[$0]) }.joined(separator: " | ") + " |\n|")
        for column in columns {
            let isText = rows.contains { switch $0[column] { case .text, .day, .time: true; default: false } }
            text.raw(isText ? " --- |" : " ---: |")
        }
        text.raw("\n")
        for row in rows {
            text.raw("|")
            for column in columns {
                text.raw(" ")
                switch row[column] {
                case .empty: break
                case .text(let value): text.raw(escaped(value))
                case .number(let value): text.number(value, places: abs(value) < 1 ? 4 : 2)
                case .day(let local): text.day(local)
                case .time(let local):
                    text.day(local)
                    text.raw(" ")
                    text.clock(local)
                case .duration(let time): text.duration(time)
                }
                text.raw(" |")
            }
            text.raw("\n")
        }
    }

    private static func escaped(_ text: String) -> String {
        var result = ""
        for character in text {
            if character.isNewline { result += " "; continue }
            if "\\|*_`<[]#".contains(character) { result += "\\" }
            result.append(character)
        }
        return result
    }
}

/// The layout of the daily files, with the workouts next to the measures. Names stay in English,
/// because programs read them.
enum JSONWriter {
    private indirect enum Value {
        case number(Double), text(String), bool(Bool), object([String: Value?])
        /// Bytes that are JSON already.
        case raw([UInt8])
    }

    static func data(_ tables: ReportTables) -> Data {
        var json = ByteWriter()
        json.raw("{\"data\":{\"metrics\":[")
        for (index, measure) in tables.measures.enumerated().sorted(by: { ($0.element.name, $0.offset) < ($1.element.name, $1.offset) }).map(\.element).enumerated() {
            if index > 0 { json.raw(",") }
            write(measure, tables, &json)
        }
        json.raw("],\"workouts\":[")
        for (index, workout) in tables.workouts.enumerated() {
            if index > 0 { json.raw(",") }
            write(object(workout), &json)
        }
        json.raw("]}}")
        return json.data
    }

    private static func write(_ measure: Measure, _ tables: ReportTables, _ json: inout ByteWriter) {
        let units = tables.report.series.first { $0.name == measure.name }?.unit ?? measure.unit
        json.raw("{\"data\":[")
        for (index, point) in measure.points.enumerated() {
            if index > 0 { json.raw(",") }
            if let high = point.high, high.isFinite {
                json.raw("{\"Max\":")
                json.number(high)
                json.raw(",")
            } else {
                json.raw("{")
            }
            if let low = point.low, low.isFinite {
                json.raw("\"Min\":")
                json.number(low)
                json.raw(",")
            }
            json.raw("\"date\":\"")
            json.stamp(point.start, tables.clock)
            if point.end > point.start {
                json.raw("\",\"end\":\"")
                json.stamp(point.end, tables.clock)
            }
            json.raw("\",")
            if point.value.isFinite {
                json.raw("\"qty\":")
                json.number(point.value)
                json.raw(",")
            }
            json.raw("\"source\":")
            write(point.source ?? "", &json)
            if let value = point.text {
                json.raw(",\"value\":")
                write(value, &json)
            }
            json.raw("}")
        }
        json.raw("],\"name\":")
        write(measure.name, &json)
        json.raw(",\"units\":")
        write(units, &json)
        json.raw("}")
    }

    /// The fields of version 2 of Health Auto Export, for what Apple Health gave.
    private static func object(_ workout: Workout) -> Value {
        let clock = LocalClock(workout.timeZone), track = WorkoutTrack(workout), totals = track.totals
        func quantity(_ value: Double?, _ units: String) -> Value? {
            value.flatMap { $0.isFinite ? .object(["qty": .number($0), "units": .text(units)]) : nil }
        }
        func stamp(_ date: Date) -> Value {
            var text = ByteWriter()
            text.stamp(date, clock)
            return .text(String(decoding: text.bytes, as: UTF8.self))
        }
        let sport = workout.sport, strokes = RunningTotal(workout.strokes), heart = totals.heart
        let location = workout.isOpenWater ? "Open Water" : sport.subSport == 17 ? "Pool" : workout.isIndoor.map { $0 ? "Indoor" : "Outdoor" }
        let energy = workout.basalEnergy.flatMap { rest in workout.activeEnergy.map { $0 + rest } }
        return .object([
            "id": .text(workout.id.uuidString), "name": .text(sport.label), "start": stamp(workout.start), "end": stamp(workout.end),
            "duration": .number(workout.duration), "source": .object(["name": .text(workout.sourceName)]),
            "location": location.map(Value.text), "isIndoor": workout.isIndoor.map(Value.bool),
            "activeEnergyBurned": quantity(workout.activeEnergy, "kcal"), "totalEnergy": quantity(energy, "kcal"),
            "intensity": quantity(workout.averageMETs, "kcal/hr·kg"),
            "distance": quantity(totals.distance.map { $0 / 1000 }, "km"), "avgSpeed": quantity(totals.speed.map { $0 * 3.6 }, "km/hr"),
            "elevationUp": quantity(totals.climb, "m"), "elevationDown": quantity(workout.elevationDescended, "m"),
            "temperature": quantity(workout.temperature, "degC"), "humidity": quantity(workout.humidity, "%"),
            "lapLength": quantity(workout.poolLength, "m"),
            "totalSwimmingStrokeCount": strokes.isEmpty ? nil : quantity(strokes.total, "count"),
            "swimCadence": sport.isSwimming ? quantity(totals.cadence, "count/min") : nil,
            "stepCadence": sport.isOnFoot ? quantity(totals.cadence, "count/min") : nil,
            "avgCyclingCadence": sport.isOnFoot || sport.isSwimming ? nil : quantity(totals.cadence, "count/min"),
            "avgPower": quantity(totals.power.average, "W"),
            "avgHeartRate": quantity(heart.average, "count/min"), "maxHeartRate": quantity(heart.maximum, "count/min"),
            "heartRate": heart.count == 0 ? nil : .object(["min": quantity(heart.minimum, "count/min"), "avg": quantity(heart.average, "count/min"),
                                                            "max": quantity(heart.maximum, "count/min")]),
            "heartRateData": heartRate(workout, clock), "route": route(workout, clock),
        ])
    }

    /// One line a minute, with the readings of the pauses too.
    private static func heartRate(_ workout: Workout, _ clock: LocalClock) -> Value? {
        var minutes: [Int: Statistics] = [:]
        for reading in workout.heartRate {
            minutes[ByteWriter.floor(Int(exactly: reading.start.timeIntervalSince1970.rounded(.down)) ?? 0, 60), default: Statistics()].add(reading.value)
        }
        var json = ByteWriter()
        for (minute, values) in minutes.sorted(by: { $0.key < $1.key }) {
            guard let average = values.average, let low = values.minimum, let high = values.maximum else { continue }
            json.raw(json.count == 0 ? "[{\"Avg\":" : ",{\"Avg\":")
            json.number(average)
            json.raw(",\"Max\":")
            json.number(high)
            json.raw(",\"Min\":")
            json.number(low)
            json.raw(",\"date\":\"")
            json.stamp(Date(timeIntervalSince1970: Double(minute) * 60), clock)
            json.raw("\",\"units\":\"count/min\"}")
        }
        guard json.count > 0 else { return nil }
        json.raw("]")
        return .raw(json.bytes)
    }

    private static func route(_ workout: Workout, _ clock: LocalClock) -> Value? {
        let points = WorkoutTrack.route(workout)
        guard !points.isEmpty else { return nil }
        var json = ByteWriter()
        for (index, point) in points.enumerated() {
            json.raw(index == 0 ? "[{" : ",{")
            for (key, value, places) in [("altitude", point.altitude, 2), ("horizontalAccuracy", point.horizontalAccuracy, 2)] {
                guard let value, value.isFinite else { continue }
                json.raw("\"\(key)\":")
                json.number(value, places: places)
                json.raw(",")
            }
            json.raw("\"latitude\":")
            json.number(point.latitude, places: 7)
            json.raw(",\"longitude\":")
            json.number(point.longitude, places: 7)
            if let speed = point.speed, speed.isFinite {
                json.raw(",\"speed\":")
                json.number(speed, places: 3)
            }
            json.raw(",\"timestamp\":\"")
            json.stamp(point.time, clock)
            json.raw("\"}")
        }
        json.raw("]")
        return .raw(json.bytes)
    }

    private static func write(_ value: Value, _ json: inout ByteWriter) {
        switch value {
        case .number(let number): if number.isFinite { json.number(number) } else { json.raw("null") }
        case .text(let text): write(text, &json)
        case .bool(let bool): json.raw(bool ? "true" : "false")
        case .raw(let bytes): json.raw(bytes)
        case .object(let fields):
            json.raw("{")
            var isFirst = true
            for (key, field) in fields.sorted(by: { $0.key < $1.key }) {
                guard let field else { continue }
                if !isFirst { json.raw(",") }
                isFirst = false
                write(key, &json)
                json.raw(":")
                write(field, &json)
            }
            json.raw("}")
        }
    }

    private static func write(_ text: String, _ json: inout ByteWriter) {
        json.byte(0x22)
        for byte in text.utf8 {
            switch byte {
            case 0x22: json.raw("\\\"")
            case 0x5C: json.raw("\\\\")
            case 0..<0x20:
                json.raw("\\u00")
                json.raw(byte < 16 ? "0" : "1")
                json.raw(String(byte % 16, radix: 16))
            default: json.byte(byte)
            }
        }
        json.byte(0x22)
    }
}
