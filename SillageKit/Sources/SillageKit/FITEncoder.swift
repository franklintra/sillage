import Foundation

/// A field of a FIT message: its number, its storage and how a real value becomes the stored one.
struct FITField: Sendable {
    enum Storage: UInt8, Sendable {
        case enumeration = 0x00, sint8 = 0x01, uint8 = 0x02, sint16 = 0x83, uint16 = 0x84
        case sint32 = 0x85, uint32 = 0x86, string = 0x07, uint32z = 0x8C, byte = 0x0D

        var size: Int {
            switch self {
            case .enumeration, .sint8, .uint8, .string, .byte: 1
            case .sint16, .uint16: 2
            case .sint32, .uint32, .uint32z: 4
            }
        }

        /// The largest and smallest values that are not the "invalid" mark of this storage.
        var range: ClosedRange<Double> {
            switch self {
            case .enumeration, .uint8, .byte: 0...254
            case .sint8: -127...126
            case .uint16: 0...65534
            case .sint16: -32767...32766
            case .uint32: 0...4294967294
            case .uint32z: 1...4294967295
            case .sint32: -2147483647...2147483646
            case .string: 0...0
            }
        }

        var invalid: UInt64 {
            switch self {
            case .enumeration, .uint8, .byte: 0xFF
            case .sint8: 0x7F
            case .uint16: 0xFFFF
            case .sint16: 0x7FFF
            case .uint32: 0xFFFF_FFFF
            case .sint32: 0x7FFF_FFFF
            case .uint32z, .string: 0
            }
        }
    }

    let number: UInt8
    let storage: Storage
    var scale: Double = 1
    var offset: Double = 0

    init(_ number: UInt8, _ storage: Storage, scale: Double = 1, offset: Double = 0) {
        (self.number, self.storage, self.scale, self.offset) = (number, storage, scale, offset)
    }
}

enum FITValue: Equatable, Sendable {
    case number(Double)
    case text(String)
    case bytes([UInt8])
}

/// A developer field: data that the FIT profile has no field for. All are arrays of bytes or one number.
struct FITDeveloperField: Sendable {
    let number: UInt8
    let name: String
    let storage: FITField.Storage
    let size: UInt8
}

/// Writes a FIT file: header, definition and data messages, CRC. Little endian, normal headers.
///
/// A definition is written again only when the fields of a message change. The sixteen local
/// message types are given out by global message number, so a file needs few definitions.
struct FITEncoder {
    private var body = Data()
    private var locals: [UInt16: UInt8] = [:]
    private var definitions: [UInt8: Data] = [:]

    mutating func write(_ message: UInt16, _ fields: [(FITField, FITValue?)],
                        developer: [(FITDeveloperField, FITValue)] = []) {
        var definition = Data(), payload = Data()
        var count: UInt8 = 0
        for (field, value) in fields {
            guard let value, let bytes = Self.encode(value, field) else { continue }
            definition.append(contentsOf: [field.number, UInt8(bytes.count), field.storage.rawValue])
            payload.append(contentsOf: bytes)
            count += 1
        }
        guard count > 0 else { return }
        let local = localType(message)
        var full = Data([0, 0])
        full.appendLittleEndian(message)
        full.append(count)
        full.append(definition)
        if !developer.isEmpty {
            full.append(UInt8(developer.count))
            for (field, value) in developer {
                full.append(contentsOf: [field.number, field.size, 0])
                var bytes = Self.encode(value, FITField(field.number, field.storage)) ?? []
                if bytes.count < Int(field.size) { bytes += Array(repeating: 0xFF, count: Int(field.size) - bytes.count) }
                payload.append(contentsOf: bytes.prefix(Int(field.size)))
            }
        }
        if definitions[local] != full {
            definitions[local] = full
            body.append(0x40 | (developer.isEmpty ? 0 : 0x20) | local)
            body.append(full)
        }
        body.append(local)
        body.append(payload)
    }

    private mutating func localType(_ message: UInt16) -> UInt8 {
        if let local = locals[message] { return local }
        let local = UInt8(locals.count % 16)
        locals = locals.filter { $0.value != local }
        locals[message] = local
        return local
    }

    func file() -> Data {
        var data = Data([14, 0x20])                       // header size, protocol 2.0 (developer fields)
        data.appendLittleEndian(UInt16(2132))             // profile version
        data.appendLittleEndian(UInt32(body.count))
        data.append(contentsOf: Array(".FIT".utf8))
        data.appendLittleEndian(Self.crc(data))
        data.append(body)
        data.appendLittleEndian(Self.crc(data))
        return data
    }

    /// nil when the value does not exist in this storage: the field is then left out of the message.
    static func encode(_ value: FITValue, _ field: FITField) -> [UInt8]? {
        switch value {
        case .text(let text):
            guard !text.isEmpty else { return nil }
            var bytes: [UInt8] = []
            for character in text {          // never cuts a character in two
                let next = Array(String(character).utf8)
                if bytes.count + next.count > 63 { break }
                bytes += next
            }
            return bytes + [0]
        case .bytes(let bytes):
            return bytes.isEmpty ? nil : bytes
        case .number(let number):
            guard number.isFinite else { return nil }
            let raw = ((number + field.offset) * field.scale).rounded()
            guard field.storage.range.contains(raw) else { return nil }
            let bits = UInt64(bitPattern: Int64(raw))
            return (0..<field.storage.size).map { UInt8(truncatingIfNeeded: bits >> (8 * UInt64($0))) }
        }
    }

    static func crc(_ data: Data) -> UInt16 {
        let table: [UInt16] = [
            0x0000, 0xCC01, 0xD801, 0x1400, 0xF001, 0x3C00, 0x2800, 0xE401,
            0xA001, 0x6C00, 0x7800, 0xB401, 0x5000, 0x9C01, 0x8801, 0x4400,
        ]
        var crc: UInt16 = 0
        for byte in data {
            for nibble in [byte & 0xF, byte >> 4] {
                crc = (crc >> 4) ^ table[Int(crc & 0xF)] ^ table[Int(nibble)]
            }
        }
        return crc
    }
}

extension Data {
    mutating func appendLittleEndian<T: FixedWidthInteger>(_ value: T) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}
