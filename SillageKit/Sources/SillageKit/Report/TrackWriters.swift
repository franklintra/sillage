import Foundation

/// GPX 1.1 with Garmin's extension for the heart rate and the cadence. nil without a route.
enum GPXWriter {
    static func data(_ workout: Workout, _ translate: Translate) -> Data? {
        let route = WorkoutTrack.route(workout), pauses = workout.pauses.filter { $0.end > $0.start }.sorted { $0.start < $1.start }
        var heart = HeldSeries(workout.heartRate, hold: WorkoutFile.hold), cadence = WorkoutTrack.cadence(workout)
        var xml = ByteWriter()
        xml.raw("""
            <?xml version="1.0" encoding="UTF-8"?>
            <gpx version="1.1" creator="Sillage" xmlns="http://www.topografix.com/GPX/1/1" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" \
            xmlns:gpxtpx="http://www.garmin.com/xmlschemas/TrackPointExtension/v1" \
            xsi:schemaLocation="http://www.topografix.com/GPX/1/1 http://www.topografix.com/GPX/1/1/gpx.xsd \
            http://www.garmin.com/xmlschemas/TrackPointExtension/v1 http://www.garmin.com/xmlschemas/TrackPointExtensionv1.xsd">
            <metadata><time>
            """)
        xml.utc(workout.start)
        xml.raw("</time></metadata>\n<trk><name>")
        xml.xml(translate(workout.sport.label))
        xml.raw("</name><src>")
        xml.xml(workout.sourceName)
        xml.raw("</src><type>")
        xml.xml(workout.sport.label.lowercased())
        xml.raw("</type><trkseg>\n")
        var pause = 0, count = 0
        for point in route {
            while pause < pauses.count, pauses[pause].end <= point.time {
                pause += 1
                // A map then draws no line across the pause.
                if count > 0 { xml.raw("</trkseg><trkseg>\n") }
                count = 0
            }
            if pause < pauses.count, pauses[pause].start <= point.time { continue }
            count += 1
            xml.raw("<trkpt lat=\"")
            xml.number(point.latitude, places: 7)
            xml.raw("\" lon=\"")
            xml.number(point.longitude, places: 7)
            xml.raw("\">")
            xml.element("ele", point.altitude, places: 2)
            xml.raw("<time>")
            xml.utc(point.time)
            xml.raw("</time>")
            let beats = TCXWriter.byte(heart.value(at: point.time), from: 1), turns = TCXWriter.byte(cadence.value(at: point.time))
            if beats != nil || turns != nil {
                xml.raw("<extensions><gpxtpx:TrackPointExtension>")
                xml.element("gpxtpx:hr", beats)
                xml.element("gpxtpx:cad", turns)
                xml.raw("</gpxtpx:TrackPointExtension></extensions>")
            }
            xml.raw("</trkpt>\n")
        }
        xml.raw("</trkseg></trk>\n</gpx>\n")
        return route.isEmpty ? nil : xml.data
    }
}

/// Garmin's Training Center format, version 2: laps and a point a second.
enum TCXWriter {
    static func data(_ workout: Workout, _ translate: Translate) -> Data {
        let track = WorkoutTrack(workout), sport = workout.sport
        var xml = ByteWriter()
        xml.raw("""
            <?xml version="1.0" encoding="UTF-8"?>
            <TrainingCenterDatabase xmlns="http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" \
            xmlns:x="http://www.garmin.com/xmlschemas/ActivityExtension/v2" \
            xsi:schemaLocation="http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2 http://www.garmin.com/xmlschemas/TrainingCenterDatabasev2.xsd">
            <Activities><Activity Sport="\(sport.isRunning ? "Running" : sport.sport == 2 ? "Biking" : "Other")"><Id>
            """)
        xml.utc(workout.start)
        xml.raw("</Id>\n")
        let laps = track.laps(), active = laps.reduce(0) { $0 + track.moving($1.span) }
        var elapsed = 0.0, first = 0
        for (index, lap) in laps.enumerated() {
            let last = index + 1 < laps.count ? track.moments[first...].firstIndex { $0.time >= lap.span.end } ?? track.moments.count : track.moments.count
            // Apple Health has the energy of the whole workout: each lap gets the part of its time.
            let energy = workout.activeEnergy.flatMap { $0.isFinite && $0 > 0 && active > 0 ? $0 / active : nil } ?? 0
            let before = (elapsed * energy).rounded(), time = track.moving(lap.span)
            elapsed += time
            write(lap, track.moments[first..<last], time, (elapsed * energy).rounded() - before, track, &xml)
            first = last
        }
        xml.raw("<Notes>")
        xml.xml("\(translate(sport.label)) – \(workout.sourceName)")
        xml.raw("</Notes></Activity></Activities>\n</TrainingCenterDatabase>\n")
        return xml.data
    }

    private static func write(_ lap: WorkoutTrack.Lap, _ moments: ArraySlice<WorkoutTrack.Moment>, _ time: TimeInterval, _ energy: Double,
                              _ track: WorkoutTrack, _ xml: inout ByteWriter) {
        let sport = track.workout.sport
        var heart = Statistics(), speed = Statistics(), power = Statistics(), cadence = Statistics()
        for moment in moments {
            heart.add(moment.heartRate)
            speed.add(moment.speed)
            power.add(moment.power)
            cadence.add(moment.cadence)
        }
        let metres = track.distance.amount(lap.span)
        xml.raw("<Lap StartTime=\"")
        xml.utc(lap.span.start)
        xml.raw("\">")
        xml.element("TotalTimeSeconds", max(0, time), places: 3)
        xml.element("DistanceMeters", metres, places: 2)
        xml.element("MaximumSpeed", speed.maximum, places: 3)
        xml.element("Calories", min(65535, max(0, energy)))
        xml.beats("AverageHeartRateBpm", heart.average)
        xml.beats("MaximumHeartRateBpm", heart.maximum)
        xml.raw("<Intensity>\(lap.isRest ? "Resting" : "Active")</Intensity>")
        if !sport.isOnFoot { xml.element("Cadence", byte(cadence.average)) }
        xml.raw("<TriggerMethod>\(lap.trigger)</TriggerMethod>\n")
        var previous: Date?
        for moment in moments {
            // A pause ends a track, as Garmin's own files do.
            if let previous, track.pauses.contains(where: { $0.start < moment.time && previous < $0.end }) { xml.raw("</Track><Track>\n") }
            if previous == nil { xml.raw("<Track>\n") }
            previous = moment.time
            write(moment, sport, &xml)
        }
        if previous != nil { xml.raw("</Track>") }
        let steps = sport.isOnFoot && !track.steps.isEmpty ? track.steps.amount(lap.span).rounded() : nil
        let strides = steps.flatMap { time > 0 ? byte($0 / 2 / time * 60) : nil }
        if metres > 0 || steps != nil || power.count > 0 {
            xml.raw("<Extensions><x:LX>")
            xml.element("x:AvgSpeed", metres > 0 && time > 0 ? metres / time : nil, places: 3)
            if !sport.isOnFoot { xml.element("x:MaxBikeCadence", byte(cadence.maximum)) }
            xml.element("x:AvgRunCadence", strides)
            if sport.isOnFoot { xml.element("x:MaxRunCadence", byte(cadence.maximum)) }
            xml.element("x:Steps", steps.map { min(65535, $0) })
            xml.element("x:AvgWatts", watts(power.average))
            xml.element("x:MaxWatts", watts(power.maximum))
            xml.raw("</x:LX></Extensions>")
        }
        xml.raw("</Lap>\n")
    }

    private static func write(_ moment: WorkoutTrack.Moment, _ sport: Sport, _ xml: inout ByteWriter) {
        xml.raw("<Trackpoint><Time>")
        xml.utc(moment.time)
        xml.raw("</Time>")
        if let point = moment.point {
            xml.raw("<Position>")
            xml.element("LatitudeDegrees", point.latitude, places: 7)
            xml.element("LongitudeDegrees", point.longitude, places: 7)
            xml.raw("</Position>")
        }
        xml.element("AltitudeMeters", moment.altitude, places: 2)
        xml.element("DistanceMeters", moment.distance, places: 2)
        xml.beats("HeartRateBpm", moment.heartRate)
        let cadence = byte(moment.cadence), watts = watts(moment.power)
        if !sport.isOnFoot { xml.element("Cadence", cadence) }
        if moment.speed != nil || watts != nil || sport.isOnFoot && cadence != nil {
            xml.raw("<Extensions><x:TPX>")
            xml.element("x:Speed", moment.speed, places: 3)
            if sport.isOnFoot { xml.element("x:RunCadence", cadence) }
            xml.element("x:Watts", watts)
            xml.raw("</x:TPX></Extensions>")
        }
        xml.raw("</Trackpoint>\n")
    }

    /// The schema wants whole numbers below 255. A value that does not fit is left out.
    static func byte(_ value: Double?, from lowest: Double = 0) -> Double? {
        value.map { $0.rounded() }.flatMap { (lowest...254).contains($0) ? $0 : nil }
    }

    private static func watts(_ value: Double?) -> Double? { value.map { $0.rounded() }.flatMap { (0...65535).contains($0) ? $0 : nil } }
}

private extension ByteWriter {
    mutating func element(_ name: String, _ value: Double?, places: Int = 0) {
        guard let value, value.isFinite else { return }
        raw("<\(name)>")
        number(value, places: places)
        raw("</\(name)>")
    }

    mutating func beats(_ name: String, _ value: Double?) {
        guard let value = TCXWriter.byte(value, from: 1) else { return }
        raw("<\(name)>")
        element("Value", value)
        raw("</\(name)>")
    }
}
