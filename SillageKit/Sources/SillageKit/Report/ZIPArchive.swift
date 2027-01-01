import Foundation

public enum ReportError: Error, Equatable {
    /// A ZIP file of more than 4 GB.
    case tooLarge
}

/// A ZIP file written part by part, so that a long sheet is never whole in memory before it is compressed.
struct ZIPArchive {
    private struct Entry {
        var name: [UInt8]
        var offset: Int
        var check: UInt32 = 0
        var packed = 0
        var size = 0
    }

    private var bytes: [UInt8] = []
    private var entries: [Entry] = []

    /// `write` gets a function that takes the content, in as many pieces as it likes.
    mutating func add(_ name: String, _ write: (_ piece: ([UInt8]) -> Void) -> Void) {
        var entry = Entry(name: Array(name.utf8), offset: bytes.count)
        bytes += Self.number(0x0403_4B50, 4) + Self.fields(entry) + Self.number(0, 2) + entry.name
        var output = bytes
        bytes = []                          // one owner, or each piece would copy the archive
        let first = output.count
        var deflate = Deflate(), check = CRC32()
        write { piece in
            check.add(piece)
            entry.size += piece.count
            deflate.add(piece, to: &output)
        }
        deflate.finish(&output)
        (entry.check, entry.packed) = (check.value, output.count - first)
        output.replaceSubrange(entry.offset + 4..<entry.offset + 28, with: Self.fields(entry))
        bytes = output
        entries.append(entry)
    }

    mutating func add(_ name: String, _ text: String) { add(name) { $0(Array(text.utf8)) } }

    func data() throws -> Data {
        var end: [UInt8] = []
        for entry in entries {
            guard entry.size <= UInt32.max, entry.offset <= UInt32.max else { throw ReportError.tooLarge }
            end += Self.number(0x0201_4B50, 4) + Self.number(20, 2) + Self.fields(entry)
            end += [UInt8](repeating: 0, count: 12) + Self.number(entry.offset, 4) + entry.name
        }
        guard bytes.count + end.count <= UInt32.max else { throw ReportError.tooLarge }
        let size = end.count
        end += Self.number(0x0605_4B50, 4) + Self.number(0, 4) + Self.number(entries.count, 2) + Self.number(entries.count, 2)
        end += Self.number(size, 4) + Self.number(bytes.count, 4) + Self.number(0, 2)
        var file = Data(capacity: bytes.count + end.count)
        file.append(contentsOf: bytes)
        file.append(contentsOf: end)
        return file
    }

    /// What the two headers of a file share: version, UTF-8 name, deflate, 1 January 1980 (the same
    /// data must give the same bytes), check, sizes.
    private static func fields(_ entry: Entry) -> [UInt8] {
        let values = [(20, 2), (0x0800, 2), (8, 2), (0, 2), (0x21, 2), (Int(entry.check), 4), (entry.packed, 4), (entry.size, 4), (entry.name.count, 2)]
        return values.flatMap { number($0.0, $0.1) }
    }

    private static func number(_ value: Int, _ size: Int) -> [UInt8] {
        (0..<size).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }
    }
}

struct CRC32 {
    private static let table: [UInt32] = (0..<256).map { index in
        (0..<8).reduce(UInt32(index)) { value, _ in value & 1 == 1 ? 0xEDB8_8320 ^ (value >> 1) : value >> 1 }
    }
    private var state = UInt32.max
    var value: UInt32 { ~state }

    mutating func add(_ bytes: [UInt8]) {
        let table = Self.table
        var current = state
        for byte in bytes { current = table[Int((current ^ UInt32(byte)) & 0xFF)] ^ (current >> 8) }
        state = current
    }
}

/// Deflate (RFC 1951) with the fixed codes. Each piece is a block of its own, and a repeat is only
/// searched inside it, so pieces should have some tens of kilobytes.
struct Deflate {
    /// The codes of the bytes, of the end of a block and of the lengths, first bit lowest.
    private static let codes: [(bits: UInt32, count: UInt32)] = (0..<288).map { symbol in
        let (code, count) = switch symbol {
        case 0..<144: (0x30 + symbol, 8)
        case 144..<256: (0x190 + symbol - 144, 9)
        case 256..<280: (symbol - 256, 7)
        default: (0xC0 + symbol - 280, 8)
        }
        return (reversed(code, count), UInt32(count))
    }
    private static let places: [UInt32] = (0..<32).map { reversed($0, 5) }

    private let codes = Self.codes
    private let places = Self.places
    private var held: UInt64 = 0
    private var count: UInt32 = 0

    private static func reversed(_ code: Int, _ count: Int) -> UInt32 {
        var result: UInt32 = 0
        for place in 0..<count { result = result << 1 | UInt32(code >> place & 1) }
        return result
    }

    private mutating func put(_ bits: UInt32, _ size: UInt32, _ output: inout [UInt8]) {
        held |= UInt64(bits) << UInt64(count)
        count += size
        while count >= 8 {
            output.append(UInt8(truncatingIfNeeded: held))
            held >>= 8
            count -= 8
        }
    }

    private mutating func symbol(_ value: Int, _ output: inout [UInt8]) {
        put(codes[value].bits, codes[value].count, &output)
    }

    mutating func add(_ input: [UInt8], to output: inout [UInt8]) {
        guard !input.isEmpty else { return }
        put(0b010, 3, &output)
        input.withUnsafeBytes { bytes in
            let size = bytes.count
            var heads = [Int32](repeating: -1, count: 1 << 15)
            var before = [Int32](repeating: -1, count: size)
            func key(_ at: Int) -> Int { Int((bytes.loadUnaligned(fromByteOffset: at, as: UInt32.self) &* 2_654_435_761) >> 17) }
            var index = 0
            while index < size {
                var length = 0, distance = 0
                if index + 4 <= size {
                    let longest = min(258, size - index)
                    let slot = key(index)
                    var candidate = Int(heads[slot]), tries = 16
                    while candidate >= 0, index - candidate <= 32768, tries > 0, length < longest {
                        // A longer repeat must also differ nowhere at the end of the best one.
                        if length == 0 || bytes[candidate + length] == bytes[index + length] {
                            var same = 0
                            while same < longest, bytes[candidate + same] == bytes[index + same] { same += 1 }
                            if same > length { (length, distance) = (same, index - candidate) }
                        }
                        candidate = Int(before[candidate])
                        tries -= 1
                    }
                    before[index] = heads[slot]
                    heads[slot] = Int32(index)
                }
                guard length >= 4 else {
                    symbol(Int(bytes[index]), &output)
                    index += 1
                    continue
                }
                repeated(length, distance, &output)
                for passed in index + 1..<index + length where passed + 4 <= size {
                    let slot = key(passed)
                    before[passed] = heads[slot]
                    heads[slot] = Int32(passed)
                }
                index += length
            }
        }
        symbol(256, &output)
    }

    private mutating func repeated(_ length: Int, _ distance: Int, _ output: inout [UInt8]) {
        let long = length - 3
        if length == 258 {
            symbol(285, &output)
        } else if long < 8 {
            symbol(257 + long, &output)
        } else {
            let top = Int.bitWidth - 1 - long.leadingZeroBitCount, extra = top - 2
            symbol(257 + 4 * (top - 1) + (long >> extra) & 3, &output)
            put(UInt32(long & (1 << extra - 1)), UInt32(extra), &output)
        }
        let far = distance - 1
        if far < 4 {
            put(places[far], 5, &output)
        } else {
            let top = Int.bitWidth - 1 - far.leadingZeroBitCount, extra = top - 1
            put(places[2 * top + (far >> extra) & 1], 5, &output)
            put(UInt32(far & (1 << extra - 1)), UInt32(extra), &output)
        }
    }

    /// An empty last block, then the bits that wait.
    mutating func finish(_ output: inout [UInt8]) {
        put(0b011, 3, &output)
        symbol(256, &output)
        if count > 0 { put(0, 8 - count, &output) }
    }
}
