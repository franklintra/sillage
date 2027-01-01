import Foundation

/// An Office Open XML workbook: one sheet per table, with real dates and numbers.
struct XLSXWriter {
    /// What a sheet can hold, headers included.
    static let rowLimit = 1_048_576
    /// The first line of `top` is the title of the sheet.
    private enum Style: Int { case plain, header, title, day, time, duration, decimal }
    private static let main = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
    private static let links = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    private static let head = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"

    struct Sheet {
        var name: String
        var table: Table
        var rows: Range<Int>
        var headerRow: Int { table.top.count + 1 }
        var filter: String { "$A$\(headerRow):$\(XLSXWriter.column(table.headers.count - 1))$\(headerRow + rows.count)" }
    }

    private var texts: [String: Int] = [:]
    private var order: [String] = []

    static func data(_ tables: [Table]) throws -> Data {
        var writer = XLSXWriter()
        return try writer.write(sheets(tables, rowLimit))
    }

    /// A table that is too long goes on in a second sheet.
    static func sheets(_ tables: [Table], _ limit: Int) -> [Sheet] {
        var names = UniqueNames(), sheets: [Sheet] = []
        for table in tables {
            let room = max(1, limit - table.top.count - 1)
            var first = 0
            repeat {
                let end = min(table.count, first + room)
                sheets.append(Sheet(name: names.sheet(table.name), table: table, rows: first..<end))
                first = end
            } while first < table.count
        }
        return sheets
    }

    private mutating func write(_ sheets: [Sheet]) throws -> Data {
        var zip = ZIPArchive()
        let numbers = 1...sheets.count
        zip.add("[Content_Types].xml", Self.head + "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\">"
            + "<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/>"
            + Self.part("/xl/workbook.xml", "sheet.main") + numbers.map { Self.part("/xl/worksheets/sheet\($0).xml", "worksheet") }.joined()
            + Self.part("/xl/styles.xml", "styles") + Self.part("/xl/sharedStrings.xml", "sharedStrings") + "</Types>")
        zip.add("_rels/.rels", Self.relations([("officeDocument", "xl/workbook.xml")]))
        zip.add("xl/_rels/workbook.xml.rels", Self.relations(numbers.map { ("worksheet", "worksheets/sheet\($0).xml") } + [("styles", "styles.xml"), ("sharedStrings", "sharedStrings.xml")]))
        zip.add("xl/workbook.xml", Self.workbook(sheets))
        zip.add("xl/styles.xml", Self.styles)
        for (index, sheet) in sheets.enumerated() {
            zip.add("xl/worksheets/sheet\(index + 1).xml") { write(sheet, isFirst: index == 0, $0) }
        }
        zip.add("xl/sharedStrings.xml") { piece in
            var xml = ByteWriter()
            xml.raw(Self.head + "<sst xmlns=\"\(Self.main)\" uniqueCount=\"\(order.count)\">")
            for text in order {
                xml.raw("<si><t xml:space=\"preserve\">")
                xml.xml(Self.escaped(text))
                xml.raw("</t></si>")
            }
            xml.raw("</sst>")
            piece(xml.bytes)
        }
        return try zip.data()
    }

    private static func part(_ name: String, _ kind: String) -> String {
        "<Override PartName=\"\(name)\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.\(kind)+xml\"/>"
    }

    private static func relations(_ targets: [(kind: String, target: String)]) -> String {
        head + "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" + targets.enumerated().map {
            "<Relationship Id=\"rId\($0 + 1)\" Type=\"\(links)/\($1.kind)\" Target=\"\($1.target)\"/>"
        }.joined() + "</Relationships>"
    }

    private static func workbook(_ sheets: [Sheet]) -> String {
        var xml = ByteWriter()
        xml.raw(head + "<workbook xmlns=\"\(main)\" xmlns:r=\"\(links)\"><bookViews><workbookView/></bookViews><sheets>")
        for (index, sheet) in sheets.enumerated() {
            xml.raw("<sheet name=\"")
            xml.xml(sheet.name)
            xml.raw("\" sheetId=\"\(index + 1)\" r:id=\"rId\(index + 1)\"/>")
        }
        xml.raw("</sheets><definedNames>")
        for (index, sheet) in sheets.enumerated() {
            xml.raw("<definedName name=\"_xlnm._FilterDatabase\" localSheetId=\"\(index)\" hidden=\"1\">")
            xml.xml("'\(sheet.name.replacingOccurrences(of: "'", with: "''"))'!\(sheet.filter)")
            xml.raw("</definedName>")
        }
        xml.raw("</definedNames></workbook>")
        return String(decoding: xml.bytes, as: UTF8.self)
    }

    /// The formats are in the order of `Style`.
    private static var styles: String {
        let formats = ["yyyy\\-mm\\-dd", "yyyy\\-mm\\-dd\\ hh:mm:ss", "[h]:mm:ss"]
        let cells = [(0, 0), (0, 1), (0, 2), (164, 0), (165, 0), (166, 0), (2, 0)]
        return head + "<styleSheet xmlns=\"\(main)\"><numFmts count=\"\(formats.count)\">"
            + formats.enumerated().map { "<numFmt numFmtId=\"\(164 + $0)\" formatCode=\"\($1)\"/>" }.joined()
            + "</numFmts><fonts count=\"3\"><font><sz val=\"11\"/><name val=\"Calibri\"/><family val=\"2\"/></font>"
            + "<font><b/><sz val=\"11\"/><name val=\"Calibri\"/><family val=\"2\"/></font><font><b/><sz val=\"14\"/><name val=\"Calibri\"/><family val=\"2\"/></font></fonts>"
            + "<fills count=\"2\"><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill></fills>"
            + "<borders count=\"1\"><border><left/><right/><top/><bottom/><diagonal/></border></borders>"
            + "<cellStyleXfs count=\"1\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\"/></cellStyleXfs><cellXfs count=\"\(cells.count)\">"
            + cells.map { "<xf numFmtId=\"\($0)\" fontId=\"\($1)\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyNumberFormat=\"1\" applyFont=\"1\"/>" }.joined()
            + "</cellXfs><cellStyles count=\"1\"><cellStyle name=\"Normal\" xfId=\"0\" builtinId=\"0\"/></cellStyles></styleSheet>"
    }

    // MARK: - Sheets

    private mutating func write(_ sheet: Sheet, isFirst: Bool, _ piece: ([UInt8]) -> Void) {
        let table = sheet.table, letters = (0..<max(3, table.headers.count)).map { Array(Self.column($0).utf8) }
        var xml = ByteWriter()
        xml.raw(Self.head + "<worksheet xmlns=\"\(Self.main)\"><sheetViews><sheetView \(isFirst ? "tabSelected=\"1\" " : "")workbookViewId=\"0\">")
        xml.raw("<pane ySplit=\"\(sheet.headerRow)\" topLeftCell=\"A\(sheet.headerRow + 1)\" activePane=\"bottomLeft\" state=\"frozen\"/></sheetView></sheetViews><cols>")
        for (index, width) in Self.widths(table, sheet.rows).enumerated() {
            xml.raw("<col min=\"\(index + 1)\" max=\"\(index + 1)\" width=\"\(width)\" customWidth=\"1\"/>")
        }
        xml.raw("</cols><sheetData>")
        for (index, cells) in table.top.enumerated() { write(cells, index + 1, letters, index == 0 ? .title : .plain, &xml) }
        write(table.headers.map(Cell.text), sheet.headerRow, letters, .header, &xml)
        for index in sheet.rows {
            write(table.row(index), sheet.headerRow + 1 + index - sheet.rows.lowerBound, letters, .plain, &xml)
            if xml.count > 1 << 17 {
                piece(xml.bytes)
                xml.removeAll()
            }
        }
        xml.raw("</sheetData><autoFilter ref=\"\(sheet.filter.replacingOccurrences(of: "$", with: ""))\"/></worksheet>")
        piece(xml.bytes)
    }

    private mutating func write(_ cells: [Cell], _ row: Int, _ letters: [[UInt8]], _ text: Style, _ xml: inout ByteWriter) {
        xml.raw("<row r=\"")
        xml.whole(row)
        xml.raw("\">")
        for (index, cell) in cells.enumerated() {
            let style: Style, value: Double
            switch cell {
            case .empty: continue
            case .number(let number):
                guard number.isFinite else { continue }
                // "62.35", but never "0.00" for a small number that is not zero.
                (style, value) = (number == number.rounded() || abs(number) < 1 ? .plain : .decimal, number)
            case .text: (style, value) = (text, 0)
            // Days since the last day of 1899, the calendar of Excel.
            case .day(let local): (style, value) = (.day, Double(ByteWriter.floor(local, 86400) + 25569))
            case .time(let local): (style, value) = (.time, Double(local) / 86400 + 25569)
            case .duration(let time):
                guard time.isFinite else { continue }
                (style, value) = (.duration, time / 86400)
            }
            xml.raw("<c r=\"")
            xml.raw(letters[index])
            xml.whole(row)
            if style != .plain {
                xml.raw("\" s=\"")
                xml.whole(style.rawValue)
            }
            if case .text(let content) = cell {
                xml.raw("\" t=\"s\"><v>")
                xml.whole(number(of: content))
            } else {
                xml.raw("\"><v>")
                if case .number = cell { xml.number(value) } else { xml.number(value, places: 10) }
            }
            xml.raw("</v></c>")
        }
        xml.raw("</row>")
    }

    private mutating func number(of text: String) -> Int {
        if let known = texts[text] { return known }
        texts[text] = order.count
        order.append(text)
        return order.count - 1
    }

    /// In a workbook `_x0041_` means "A", so the same characters in a text need their own escape.
    private static func escaped(_ text: String) -> String {
        text.contains("_x") ? text.replacingOccurrences(of: "_(?=x[0-9A-Fa-f]{4}_)", with: "_x005F_", options: .regularExpression) : text
    }

    /// Wide enough for the header with its arrow, and for the first lines.
    private static func widths(_ table: Table, _ rows: Range<Int>) -> [Int] {
        var widths = table.headers.map { $0.count + 4 }
        for index in rows.prefix(200) {
            for (column, cell) in table.row(index).enumerated() {
                let length = switch cell {
                case .text(let text): text.count + 2
                case .time: 20
                case .day: 12
                default: 10
                }
                widths[column] = max(widths[column], length)
            }
        }
        return widths.map { min(50, $0) }
    }

    /// 0 is "A", 26 is "AA".
    static func column(_ index: Int) -> String {
        var name = "", rest = index + 1
        while rest > 0 {
            name = String(UnicodeScalar(UInt8(65 + (rest - 1) % 26))) + name
            rest = (rest - 1) / 26
        }
        return name
    }
}
