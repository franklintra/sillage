import Foundation

/// Text built as bytes: an export can have a million lines, and a `String` of that size is slow to grow.
struct ByteWriter {
    private(set) var bytes: [UInt8] = []
    private static let powers: [Double] = [1, 10, 100, 1e3, 1e4, 1e5, 1e6, 1e7, 1e8, 1e9, 1e10]

    var data: Data { Data(bytes) }
    var count: Int { bytes.count }

    mutating func removeAll() { bytes.removeAll(keepingCapacity: true) }
    mutating func byte(_ value: UInt8) { bytes.append(value) }
    mutating func raw(_ text: String) { bytes.append(contentsOf: text.utf8) }
    mutating func raw(_ other: [UInt8]) { bytes.append(contentsOf: other) }

    mutating func whole(_ value: Int, width: Int = 1) {
        if value < 0 { byte(0x2D) }
        var rest = value.magnitude, digits = 0
        let first = bytes.count
        while rest > 0 || digits < width {
            bytes.append(0x30 + UInt8(rest % 10))
            rest /= 10
            digits += 1
        }
        bytes[first...].reverse()
    }

    /// A number with a point, without an exponent and without zeros at its end. Nothing when it is not finite.
    mutating func number(_ value: Double, places: Int = 6) {
        guard value.isFinite else { return }
        let scale = Self.powers[places], scaled = (value * scale).rounded()
        guard abs(scaled) < 9e15 else { return raw("\(value)") }
        let all = Int(abs(scaled)), unit = Int(scale)
        if scaled < 0 { byte(0x2D) }
        whole(all / unit)
        var part = all % unit, width = places
        guard part > 0 else { return }
        while part % 10 == 0 { part /= 10; width -= 1 }
        byte(0x2E)
        whole(part, width: width)
    }

    // MARK: - Times

    /// `2026-06-01`, from seconds of local time.
    mutating func day(_ local: Int) {
        let (year, month, day) = Self.civil(Self.floor(local, 86400))
        whole(year, width: 4)
        byte(0x2D)
        whole(month, width: 2)
        byte(0x2D)
        whole(day, width: 2)
    }

    /// `08:00:00`
    mutating func clock(_ local: Int) {
        let second = local - Self.floor(local, 86400) * 86400
        whole(second / 3600, width: 2)
        byte(0x3A)
        whole(second / 60 % 60, width: 2)
        byte(0x3A)
        whole(second % 60, width: 2)
    }

    /// `2026-06-01 08:00:00 +0200`, as in the daily files.
    mutating func stamp(_ date: Date, _ zone: LocalClock) {
        let local = zone.seconds(date), offset = zone.offset(date)
        day(local)
        byte(0x20)
        clock(local)
        raw(offset < 0 ? " -" : " +")
        whole(abs(offset) / 3600, width: 2)
        whole(abs(offset) / 60 % 60, width: 2)
    }

    /// `2026-06-01T06:00:00Z`, with milliseconds when there are some.
    mutating func utc(_ date: Date) {
        let thousandths = Int(exactly: (date.timeIntervalSince1970 * 1000).rounded()) ?? 0
        let second = Self.floor(thousandths, 1000)
        day(second)
        byte(0x54)
        clock(second)
        if thousandths != second * 1000 {
            byte(0x2E)
            whole(thousandths - second * 1000, width: 3)
        }
        byte(0x5A)
    }

    /// `1:05:33`. Never `5:33`, which a spreadsheet reads as five hours.
    mutating func duration(_ time: TimeInterval) {
        let seconds = Int(exactly: max(0, time).rounded()) ?? 0
        whole(seconds / 3600)
        byte(0x3A)
        whole(seconds / 60 % 60, width: 2)
        byte(0x3A)
        whole(seconds % 60, width: 2)
    }

    static func floor(_ value: Int, _ step: Int) -> Int { value >= 0 ? value / step : (value + 1) / step - 1 }

    /// Year, month and day of a number of days since 1970. `Calendar` takes microseconds for each date.
    private static func civil(_ days: Int) -> (Int, Int, Int) {
        let z = days + 719_468, era = floor(z, 146_097), dayOfEra = z - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let shifted = (5 * dayOfYear + 2) / 153, month = shifted < 10 ? shifted + 3 : shifted - 9
        return (yearOfEra + era * 400 + (month <= 2 ? 1 : 0), month, dayOfYear - (153 * shifted + 2) / 5 + 1)
    }

    // MARK: - XML

    /// Text or attribute. XML has no way to write most control characters, so they go.
    mutating func xml(_ text: String) {
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x26: raw("&amp;")
            case 0x3C: raw("&lt;")
            case 0x3E: raw("&gt;")
            case 0x22: raw("&quot;")
            case 0x0D: raw("&#13;")
            case 0x09, 0x0A: byte(UInt8(scalar.value))
            case 0..<0x20, 0x7F, 0xFFFE, 0xFFFF: break
            default: bytes.append(contentsOf: UTF8.encode(scalar) ?? .init())
            }
        }
    }
}

/// Turns dates into seconds of local time. It asks the time zone once per quarter of an hour: no
/// zone changes its clock at another moment, and the question is slow.
final class LocalClock {
    private let zone: TimeZone
    private var quarter = Int.min
    private var shift = 0

    init(_ zone: TimeZone) { self.zone = zone }

    func offset(_ date: Date) -> Int {
        let current = ByteWriter.floor(Self.whole(date), 900)
        if current != quarter { (quarter, shift) = (current, zone.secondsFromGMT(for: date)) }
        return shift
    }

    func seconds(_ date: Date) -> Int { Self.whole(date) + offset(date) }

    private static func whole(_ date: Date) -> Int { Int(exactly: date.timeIntervalSince1970.rounded(.down)) ?? 0 }
}
