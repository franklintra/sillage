import Foundation

/// Turns a workout into a FIT activity file: one record a second, laps, pool lengths, one session.
///
/// Nothing is made up. A field whose source has no data is left out, and a reading is held only
/// for a short time after it was taken, so a sensor that stops leaves a hole in the file.
public struct WorkoutFile {
    /// How long a reading of an instant stream stays valid, in seconds.
    static let hold: TimeInterval = 15
    /// A rest in the pool shorter than this is the turn, not a rest.
    static let shortestRest: TimeInterval = 10

    private let workout: Workout
    private let sport: Sport
    private let distance: RunningTotal
    private let steps: RunningTotal
    private let strokes: RunningTotal
    private let pauses: [Workout.Span]

    private struct Second {
        var time: Date
        var heartRate, cadence, power, speed, altitude, distance: Double?
        var stride, contact, oscillation: Double?
        var point: RoutePoint?
    }

    public init(_ workout: Workout) {
        self.workout = workout
        sport = workout.sport
        pauses = workout.pauses.filter { $0.end > $0.start }.sorted { $0.start < $1.start }
        steps = RunningTotal(workout.steps)
        strokes = RunningTotal(workout.strokes)
        var metres = workout.distances
        if metres.isEmpty, workout.route.count > 1 {
            metres = zip(workout.route, workout.route.dropFirst()).map { Reading($0.time, $1.time, Climb.metres($0, $1)) }
        }
        // The pool counts whole lengths, and the app that recorded knows its own total best.
        let measured = metres.reduce(0) { $0 + $1.value }
        if let total = workout.distance, total > 0, measured > 0 {
            metres = metres.map { Reading($0.start, $0.end, $0.value * total / measured) }
        }
        distance = RunningTotal(metres)
    }

    public func data() -> Data {
        var fit = FITEncoder()
        let seconds = self.seconds()
        let lengths = self.lengths()
        let laps = self.laps(lengths)
        header(&fit)
        event(&fit, workout.start, event: 0, type: 0)
        var pending = pauses[...]
        for second in seconds {
            while let pause = pending.first, pause.start <= second.time {
                event(&fit, pause.start, event: 0, type: 1)
                event(&fit, pause.end, event: 0, type: 0)
                pending = pending.dropFirst()
            }
            record(&fit, second)
        }
        for (index, length) in lengths.enumerated() { write(&fit, length, index) }
        for (index, lap) in laps.enumerated() { write(&fit, lap, index, seconds, lengths) }
        event(&fit, workout.end, event: 8, type: 4)
        session(&fit, seconds, laps.count, lengths)
        activity(&fit)
        return fit.file()
    }

    // MARK: - Streams

    private func seconds() -> [Second] {
        let first = workout.start.timeIntervalSince1970.rounded(.down)
        let count = Int(workout.end.timeIntervalSince1970.rounded(.down) - first)
        guard count >= 0, count < 7 * 86400 else { return [] }
        var heart = HeldSeries(workout.heartRate, hold: Self.hold)
        var power = HeldSeries(workout.power, hold: Self.hold)
        var speed = HeldSeries(workout.speed, hold: Self.hold)
        var pedals = HeldSeries(workout.cyclingCadence, hold: Self.hold)
        var stride = HeldSeries(workout.strideLength, hold: Self.hold)
        var contact = HeldSeries(workout.contactTime, hold: Self.hold)
        var oscillation = HeldSeries(workout.oscillation, hold: Self.hold)
        var stepRate = HeldSeries(Self.rates(workout.steps), hold: 0)
        var metreRate = HeldSeries(Self.rates(workout.distances), hold: 0)
        let route = workout.route.sorted { $0.time < $1.time }
        var place = 0, pause = 0
        var result: [Second] = []
        result.reserveCapacity(count + 1)
        for offset in 0...count {
            let time = Date(timeIntervalSince1970: first + Double(offset))
            while pause < pauses.count, pauses[pause].end <= time { pause += 1 }
            let paused = pause < pauses.count && pauses[pause].start <= time
            var second = Second(time: time)
            second.heartRate = heart.value(at: time)
            second.power = power.value(at: time)
            second.speed = speed.value(at: time)
            second.stride = stride.value(at: time)
            second.contact = contact.value(at: time)
            second.oscillation = oscillation.value(at: time)
            let feet = stepRate.value(at: time).map { $0 * 30 }      // steps a second to strides a minute
            second.cadence = sport.isOnFoot ? feet : pedals.value(at: time)
            while place + 1 < route.count, route[place + 1].time <= time.addingTimeInterval(0.999) { place += 1 }
            if place < route.count, abs(route[place].time.timeIntervalSince(time)) < 3 {
                second.point = route[place]
                second.altitude = route[place].altitude
            }
            let pace = metreRate.value(at: time)
            if second.speed == nil { second.speed = second.point?.speed.flatMap { $0 >= 0 ? $0 : nil } ?? pace }
            if !distance.isEmpty { second.distance = distance.value(at: time) }
            if paused { continue }
            let measured = second.heartRate != nil || second.point != nil || second.power != nil
                || second.cadence != nil || second.speed != nil
            if measured { result.append(second) }
        }
        return result
    }

    /// Amount per second of each reading that covers a time.
    private static func rates(_ readings: [Reading]) -> [Reading] {
        readings.compactMap { reading in
            let length = reading.end.timeIntervalSince(reading.start)
            return length > 0 ? Reading(reading.start, reading.end, reading.value / length) : nil
        }
    }

    // MARK: - Laps and lengths

    private struct Lap {
        var span: Workout.Span
        var trigger: Double     // manual 0, distance 2, session end 7
    }

    private struct Length {
        var span: Workout.Span
        var active: Bool
        var style: Int?
        var strokes: Double
    }

    /// The lengths of the pool, with the rests between them.
    private func lengths() -> [Length] {
        guard sport.isSwimming, let pool = workout.poolLength, pool > 0 else { return [] }
        var result: [Length] = []
        for length in workout.lengths.sorted(by: { $0.span.start < $1.span.start }) where length.span.duration > 0 {
            if let last = result.last, length.span.start.timeIntervalSince(last.span.end) >= Self.shortestRest {
                result.append(Length(span: .init(last.span.end, length.span.start), active: false, strokes: 0))
            }
            result.append(Length(span: length.span, active: true, style: length.style,
                                 strokes: strokes.amount(length.span).rounded()))
        }
        if let last = result.last, workout.end.timeIntervalSince(last.span.end) >= Self.shortestRest {
            result.append(Length(span: .init(last.span.end, workout.end), active: false, strokes: 0))
        }
        return result
    }

    private func laps(_ lengths: [Length]) -> [Lap] {
        let whole = Workout.Span(workout.start, workout.end)
        // Segments are the sets of a swim and the runs of a ski day. Elsewhere the Watch writes
        // one per kilometre and one per mile at once, so they would overlap.
        let marks = sport.isSwimming || [13, 14].contains(sport.sport) ? workout.segments : workout.laps
        let spans = marks.filter { $0.duration >= 1 }.sorted { $0.start < $1.start }
        if !spans.isEmpty { return spans.map { Lap(span: $0, trigger: 0) } }
        guard let step = sport.autoLap, distance.total >= step else { return [Lap(span: whole, trigger: 7)] }
        var result: [Lap] = []
        var start = workout.start
        var target = step
        while let end = distance.time(reaching: target), end < workout.end {
            result.append(Lap(span: .init(start, end), trigger: 2))
            start = end
            target += step
        }
        if workout.end.timeIntervalSince(start) >= 1 { result.append(Lap(span: .init(start, workout.end), trigger: 7)) }
        return result
    }

    /// Time of a span without its pauses.
    private func moving(_ span: Workout.Span) -> TimeInterval {
        pauses.reduce(span.duration) { time, pause in
            time - max(0, min(pause.end, span.end).timeIntervalSince(max(pause.start, span.start)))
        }
    }

    // MARK: - Messages

    private func header(_ fit: inout FITEncoder) {
        let start = Self.time(workout.start)
        let product = workout.productType.map(FITValue.text)
        let serial = Double(workout.id.uuid.0) * 65536 + Double(workout.id.uuid.1) * 256 + Double(workout.id.uuid.2) + 1
        fit.write(0, [(.init(0, .enumeration), .number(4)), (.init(1, .uint16), .number(255)),
                      (.init(3, .uint32z), .number(serial)), (.init(4, .uint32), start), (.init(8, .string), product)])
        fit.write(49, [(.init(0, .uint16), .number(1))])
        let source = [workout.sourceName, workout.sourceVersion.map { "(\($0))" }].compactMap { $0 }.joined(separator: " ")
        fit.write(23, [(.init(253, .uint32), start), (.init(0, .uint8), .number(0)), (.init(2, .uint16), .number(255)),
                       (.init(25, .enumeration), .number(5)), (.init(19, .string), .text(source)), (.init(27, .string), product)])
        fit.write(207, [(.init(1, .byte), .bytes(Dev.application)), (.init(3, .uint8), .number(0)), (.init(4, .uint32), .number(1))])
        for field in Dev.all {
            fit.write(206, [(.init(0, .uint8), .number(0)), (.init(1, .uint8), .number(Double(field.number))),
                            (.init(2, .uint8), .number(Double(field.storage.rawValue))), (.init(3, .string), .text(field.name))])
        }
        fit.write(12, [(.init(0, .enumeration), .number(Double(sport.sport))), (.init(1, .enumeration), .number(Double(sport.subSport))),
                       (.init(3, .string), .text(sport.label))])
    }

    private func event(_ fit: inout FITEncoder, _ time: Date, event: Double, type: Double) {
        fit.write(21, [(.init(253, .uint32), Self.time(time)), (.init(3, .uint32), .number(0)), (.init(0, .enumeration), .number(event)),
                       (.init(1, .enumeration), .number(type)), (.init(4, .uint8), .number(0))])
    }

    private func record(_ fit: inout FITEncoder, _ s: Second) {
        let cadence = Self.split(s.cadence)
        // Ratio of the bounce to the step: both in millimetres, in percent.
        let ratio = s.oscillation.flatMap { bounce in s.stride.flatMap { $0 > 0 ? bounce / $0 : nil } }
        fit.write(20, [
            (.init(253, .uint32), Self.time(s.time)),
            (.init(0, .sint32), s.point.map { .number(Self.semicircles($0.latitude)) }),
            (.init(1, .sint32), s.point.map { .number(Self.semicircles($0.longitude)) }),
            (.init(31, .uint8), Self.number(s.point?.horizontalAccuracy)),
            (.init(78, .uint32, scale: 5, offset: 500), Self.number(s.altitude)),
            (.init(3, .uint8), Self.number(s.heartRate)),
            (.init(4, .uint8), Self.number(cadence?.whole)),
            (.init(53, .uint8, scale: 128), Self.number(cadence?.part)),
            (.init(5, .uint32, scale: 100), Self.number(s.distance)),
            (.init(73, .uint32, scale: 1000), Self.number(s.speed)),
            (.init(7, .uint16), Self.number(s.power)),
            (.init(39, .uint16, scale: 10), Self.number(s.oscillation.map { $0 * 10 })),
            (.init(41, .uint16, scale: 10), Self.number(s.contact)),
            (.init(83, .uint16, scale: 100), Self.number(ratio)),
            (.init(85, .uint16, scale: 10), Self.number(s.stride.map { $0 * 1000 })),
        ])
    }

    private func write(_ fit: inout FITEncoder, _ length: Length, _ index: Int) {
        let pool = workout.poolLength ?? 0, time = length.span.duration
        fit.write(101, [
            (.init(254, .uint16), .number(Double(index))), (.init(253, .uint32), Self.time(length.span.end)),
            (.init(0, .enumeration), .number(28)), (.init(1, .enumeration), .number(1)),
            (.init(2, .uint32), Self.time(length.span.start)),
            (.init(3, .uint32, scale: 1000), .number(time)), (.init(4, .uint32, scale: 1000), .number(time)),
            (.init(5, .uint16), length.active ? .number(length.strokes) : nil),
            (.init(6, .uint16, scale: 1000), length.active ? .number(pool / time) : nil),
            (.init(7, .enumeration), length.active ? .number(Self.stroke(length.style)) : nil),
            (.init(9, .uint8), length.active ? .number(length.strokes / time * 60) : nil),
            (.init(12, .enumeration), .number(length.active ? 1 : 0)),
        ])
    }

    private func write(_ fit: inout FITEncoder, _ lap: Lap, _ index: Int, _ seconds: [Second], _ lengths: [Length]) {
        let inside = Self.slice(seconds, lap.span)
        let stats = Totals(inside), time = moving(lap.span)
        let metres = distance.isEmpty ? nil : distance.amount(lap.span)
        let own = lengths.enumerated().filter { $0.element.span.start >= lap.span.start.addingTimeInterval(-0.5) && $0.element.span.end <= lap.span.end.addingTimeInterval(0.5) }
        let active = own.filter(\.element.active)
        let cadence = Self.split(cadence(stats, lap.span, time)), top = Self.split(stats.cadence.maximum)
        let climb = Climb.measure(inside.compactMap(\.altitude))
        let hasRoute = inside.contains { $0.altitude != nil }
        let styles = Set(active.map { Self.stroke($0.element.style) })
        fit.write(19, [
            (.init(254, .uint16), .number(Double(index))), (.init(253, .uint32), Self.time(lap.span.end)),
            (.init(0, .enumeration), .number(9)), (.init(1, .enumeration), .number(1)),
            (.init(2, .uint32), Self.time(lap.span.start)),
            (.init(7, .uint32, scale: 1000), .number(lap.span.duration)), (.init(8, .uint32, scale: 1000), .number(time)),
            (.init(9, .uint32, scale: 100), Self.number(metres)),
            (.init(10, .uint32), cycles(lap.span)),
            (.init(13, .uint16, scale: 1000), Self.number(metres.flatMap { time > 0 ? $0 / time : nil })),
            (.init(110, .uint32, scale: 1000), Self.number(metres.flatMap { time > 0 ? $0 / time : nil })),
            (.init(111, .uint32, scale: 1000), Self.number(stats.speed.maximum)),
            (.init(15, .uint8), Self.number(stats.heart.average)), (.init(16, .uint8), Self.number(stats.heart.maximum)),
            (.init(63, .uint8), Self.number(stats.heart.minimum)),
            (.init(17, .uint8), Self.number(cadence?.whole)), (.init(80, .uint8, scale: 128), Self.number(cadence?.part)),
            (.init(18, .uint8), Self.number(top?.whole)), (.init(81, .uint8, scale: 128), Self.number(top?.part)),
            (.init(19, .uint16), Self.number(stats.power.average)), (.init(20, .uint16), Self.number(stats.power.maximum)),
            (.init(21, .uint16), hasRoute ? .number(climb.up) : nil), (.init(22, .uint16), hasRoute ? .number(climb.down) : nil),
            (.init(77, .uint16, scale: 10), Self.number(stats.oscillation.average.map { $0 * 10 })),
            (.init(79, .uint16, scale: 10), Self.number(stats.contact.average)),
            (.init(118, .uint16, scale: 100), Self.number(stats.ratio)),
            (.init(120, .uint16, scale: 10), Self.number(stats.stride.average.map { $0 * 1000 })),
            (.init(24, .enumeration), .number(lap.trigger)),
            (.init(25, .enumeration), .number(Double(sport.sport))), (.init(39, .enumeration), .number(Double(sport.subSport))),
            (.init(32, .uint16), own.isEmpty ? nil : .number(Double(own.count))),
            (.init(40, .uint16), own.isEmpty ? nil : .number(Double(active.count))),
            (.init(35, .uint16), own.first.map { .number(Double($0.offset)) }),
            (.init(38, .enumeration), styles.isEmpty ? nil : .number(styles.count == 1 ? styles.first! : 5)),
        ])
    }

    private func session(_ fit: inout FITEncoder, _ seconds: [Second], _ laps: Int, _ lengths: [Length]) {
        let stats = Totals(seconds), whole = Workout.Span(workout.start, workout.end)
        let cadence = Self.split(cadence(stats, whole, workout.duration)), top = Self.split(stats.cadence.maximum)
        let metres = workout.distance ?? (distance.isEmpty ? nil : distance.total)
        let active = lengths.filter(\.active)
        let moving = active.isEmpty ? nil : active.reduce(0) { $0 + $1.span.duration }
        let pace = metres.flatMap { $0 > 0 && workout.duration > 0 ? $0 / workout.duration : nil }
        let altitudes = seconds.compactMap(\.altitude), climb = Climb.measure(altitudes)
        let height = altitudes.reduce(into: Statistics()) { $0.add($1) }
        let points = seconds.compactMap(\.point)
        var developer: [(FITDeveloperField, FITValue)] = [
            (Dev.id, .bytes(Self.bytes(workout.id))), (Dev.activity, .number(Double(workout.activity))),
        ]
        if let indoor = workout.isIndoor { developer.append((Dev.indoor, .number(indoor ? 1 : 0))) }
        if let humidity = workout.humidity { developer.append((Dev.humidity, .number(humidity * 100))) }
        if let effort = workout.averageMETs { developer.append((Dev.effort, .number(effort * 100))) }
        if let rest = workout.basalEnergy { developer.append((Dev.restingEnergy, .number(rest))) }
        fit.write(18, [
            (.init(254, .uint16), .number(0)), (.init(253, .uint32), Self.time(workout.end)),
            (.init(0, .enumeration), .number(8)), (.init(1, .enumeration), .number(1)), (.init(28, .enumeration), .number(0)),
            (.init(2, .uint32), Self.time(workout.start)),
            (.init(5, .enumeration), .number(Double(sport.sport))), (.init(6, .enumeration), .number(Double(sport.subSport))),
            (.init(7, .uint32, scale: 1000), .number(whole.duration)), (.init(8, .uint32, scale: 1000), .number(workout.duration)),
            (.init(9, .uint32, scale: 100), Self.number(metres)),
            (.init(10, .uint32), cycles(whole)), (.init(11, .uint16), Self.number(workout.activeEnergy)),
            (.init(14, .uint16, scale: 1000), Self.number(pace)), (.init(124, .uint32, scale: 1000), Self.number(pace)),
            (.init(125, .uint32, scale: 1000), Self.number(stats.speed.maximum)),
            (.init(16, .uint8), Self.number(stats.heart.average)), (.init(17, .uint8), Self.number(stats.heart.maximum)),
            (.init(64, .uint8), Self.number(stats.heart.minimum)),
            (.init(18, .uint8), Self.number(cadence?.whole)), (.init(92, .uint8, scale: 128), Self.number(cadence?.part)),
            (.init(19, .uint8), Self.number(top?.whole)), (.init(93, .uint8, scale: 128), Self.number(top?.part)),
            (.init(20, .uint16), Self.number(stats.power.average)), (.init(21, .uint16), Self.number(stats.power.maximum)),
            (.init(22, .uint16), Self.number(workout.elevationAscended ?? (altitudes.isEmpty ? nil : climb.up))),
            (.init(23, .uint16), Self.number(workout.elevationDescended ?? (altitudes.isEmpty ? nil : climb.down))),
            (.init(126, .uint32, scale: 5, offset: 500), Self.number(height.average)),
            (.init(127, .uint32, scale: 5, offset: 500), Self.number(height.minimum)),
            (.init(128, .uint32, scale: 5, offset: 500), Self.number(height.maximum)),
            (.init(89, .uint16, scale: 10), Self.number(stats.oscillation.average.map { $0 * 10 })),
            (.init(91, .uint16, scale: 10), Self.number(stats.contact.average)),
            (.init(132, .uint16, scale: 100), Self.number(stats.ratio)),
            (.init(134, .uint16, scale: 10), Self.number(stats.stride.average.map { $0 * 1000 })),
            (.init(57, .sint8), Self.number(workout.temperature)),
            (.init(25, .uint16), .number(0)), (.init(26, .uint16), .number(Double(laps))),
            (.init(44, .uint16, scale: 100), Self.number(workout.poolLength)),
            (.init(46, .enumeration), workout.poolLength.map { _ in .number(0) }),
            (.init(33, .uint16), lengths.isEmpty ? nil : .number(Double(active.count))),
            (.init(47, .uint16), lengths.isEmpty ? nil : .number(Double(active.count))),
            (.init(59, .uint32, scale: 1000), Self.number(moving)),
            (.init(29, .sint32), points.map(\.latitude).max().map { .number(Self.semicircles($0)) }),
            (.init(30, .sint32), points.map(\.longitude).max().map { .number(Self.semicircles($0)) }),
            (.init(31, .sint32), points.map(\.latitude).min().map { .number(Self.semicircles($0)) }),
            (.init(32, .sint32), points.map(\.longitude).min().map { .number(Self.semicircles($0)) }),
        ], developer: developer)
    }

    private func activity(_ fit: inout FITEncoder) {
        let local = workout.end.addingTimeInterval(Double(workout.timeZone.secondsFromGMT(for: workout.end)))
        fit.write(34, [(.init(253, .uint32), Self.time(workout.end)), (.init(0, .uint32, scale: 1000), .number(workout.duration)),
                       (.init(1, .uint16), .number(1)), (.init(2, .enumeration), .number(0)), (.init(3, .enumeration), .number(26)),
                       (.init(4, .enumeration), .number(1)), (.init(5, .uint32), Self.time(local))])
    }

    // MARK: - Small parts

    /// The FIT "cycles": strides on foot (two steps), strokes in the water.
    private func cycles(_ span: Workout.Span) -> FITValue? {
        if sport.isSwimming { return strokes.isEmpty ? nil : .number(strokes.amount(span)) }
        return sport.isOnFoot && !steps.isEmpty ? .number(steps.amount(span) / 2) : nil
    }

    /// On foot and in the water, the strides or strokes over the time: the seconds without any count too.
    private func cadence(_ stats: Totals, _ span: Workout.Span, _ time: TimeInterval) -> Double? {
        if sport.isSwimming { return strokes.isEmpty || time <= 0 ? nil : strokes.amount(span) / time * 60 }
        guard sport.isOnFoot else { return stats.cadence.average }
        return steps.isEmpty || time <= 0 ? nil : steps.amount(span) / 2 / time * 60
    }

    private struct Totals {
        var heart = Statistics(), cadence = Statistics(), power = Statistics(), speed = Statistics()
        var stride = Statistics(), contact = Statistics(), oscillation = Statistics()

        init(_ seconds: some Sequence<Second>) {
            for second in seconds {
                heart.add(second.heartRate)
                cadence.add(second.cadence)
                power.add(second.power)
                speed.add(second.speed)
                stride.add(second.stride)
                contact.add(second.contact)
                oscillation.add(second.oscillation)
            }
        }

        var ratio: Double? {
            guard let bounce = oscillation.average, let step = stride.average, step > 0 else { return nil }
            return bounce / step
        }
    }

    private static func slice(_ seconds: [Second], _ span: Workout.Span) -> [Second] {
        seconds.filter { $0.time >= span.start.addingTimeInterval(-0.5) && $0.time < span.end }
    }

    private static func number(_ value: Double?) -> FITValue? { value.map(FITValue.number) }

    /// FIT counts the seconds from the last day of 1989.
    private static func time(_ date: Date) -> FITValue { .number((date.timeIntervalSince1970 - 631_065_600).rounded(.down)) }

    private static func semicircles(_ degrees: Double) -> Double { degrees * 2_147_483_648 / 180 }

    private static func split(_ cadence: Double?) -> (whole: Double, part: Double)? {
        guard let cadence, cadence.isFinite, cadence >= 0 else { return nil }
        let rounded = (cadence * 128).rounded(.down) / 128
        return (rounded.rounded(.down), rounded - rounded.rounded(.down))
    }

    /// `HKSwimmingStrokeStyle` to the FIT strokes.
    private static func stroke(_ style: Int?) -> Double {
        switch style {
        case 2: 0       // freestyle
        case 3: 1       // backstroke
        case 4: 2       // breaststroke
        case 5: 3       // butterfly
        case 6: 4       // kickboard, a drill
        default: 5      // mixed
        }
    }

    private static func bytes(_ id: UUID) -> [UInt8] { withUnsafeBytes(of: id.uuid) { Array($0) } }

    private enum Dev {
        /// Names this app as the author of the developer fields.
        static let application: [UInt8] = Array("sillage.export.1".utf8)
        static let id = FITDeveloperField(number: 0, name: "SESSION UUID", storage: .byte, size: 16)
        static let indoor = FITDeveloperField(number: 1, name: "SESSION INDOOR", storage: .uint8, size: 1)
        static let activity = FITDeveloperField(number: 2, name: "SESSION ACTIVITY TYPE", storage: .uint16, size: 2)
        static let humidity = FITDeveloperField(number: 3, name: "SESSION WEATHER HUMIDITY", storage: .uint16, size: 2)
        static let effort = FITDeveloperField(number: 4, name: "AVG METs", storage: .uint16, size: 2)
        static let restingEnergy = FITDeveloperField(number: 5, name: "RESTING ENERGY", storage: .uint16, size: 2)
        static let all = [id, indoor, activity, humidity, effort, restingEnergy]
    }
}
