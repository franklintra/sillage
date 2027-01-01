import UIKit

/// The pages of a PDF and a place on them that moves down. Drawn by hand and not with SwiftUI: its renderer works
/// on the main thread only, and a report can have a hundred charts.
final class PDFCanvas {
    static let size = CGSize(width: 595.2, height: 841.8)     // A4
    static let margin: CGFloat = 44

    /// A printed page is white, whatever the mode of the phone.
    enum Ink {
        static let text = UIColor(white: 0.11, alpha: 1)
        static let second = UIColor(white: 0.40, alpha: 1)
        static let line = UIColor(white: 0.88, alpha: 1)
        static let tile = UIColor(red: 0.95, green: 0.97, blue: 0.98, alpha: 1)
        static let accent = UIColor(red: 0.043, green: 0.431, blue: 0.549, alpha: 1)
        static let red = UIColor(red: 0.78, green: 0.18, blue: 0.27, alpha: 1)
        static let orange = UIColor(red: 0.82, green: 0.42, blue: 0.05, alpha: 1)
        static let indigo = UIColor(red: 0.34, green: 0.33, blue: 0.75, alpha: 1)
        static let green = UIColor(red: 0.18, green: 0.52, blue: 0.30, alpha: 1)
        static let brown = UIColor(red: 0.50, green: 0.40, blue: 0.28, alpha: 1)
    }

    private let context: UIGraphicsPDFRendererContext
    private let footer: String
    private let total: Int?
    private(set) var pages = 0
    var y: CGFloat = 0

    let left = PDFCanvas.margin, right = PDFCanvas.size.width - PDFCanvas.margin
    let bottom = PDFCanvas.size.height - PDFCanvas.margin - 14
    var width: CGFloat { right - left }
    var cg: CGContext { context.cgContext }
    var isAtTop: Bool { y <= PDFCanvas.margin }

    init(_ context: UIGraphicsPDFRendererContext, footer: String, total: Int?) {
        (self.context, self.footer, self.total) = (context, footer, total)
    }

    func newPage() {
        context.beginPage()
        pages += 1
        y = PDFCanvas.margin
        let place = PDFCanvas.size.height - PDFCanvas.margin + 2
        text(footer, CGRect(x: left, y: place, width: width * 0.75, height: 12), size: 7.5, color: Ink.second)
        let count = total ?? pages, page = pages
        text(String(localized: "Page \(page) of \(count)"), CGRect(x: right - 120, y: place, width: 120, height: 12), size: 7.5, color: Ink.second, align: .right)
    }

    /// Goes to the next page when less than `height` is left on this one.
    func need(_ height: CGFloat) { if y + height > bottom { newPage() } }

    // MARK: - Drawing

    /// Not the font of the system: it swaps its digits and colons for others that have no text in a PDF, so a copied
    /// "8:30" comes out as "8 30".
    static func font(_ size: CGFloat, _ weight: UIFont.Weight = .regular) -> UIFont {
        let name = "HelveticaNeue" + ([.bold: "-Bold", .semibold: "-Bold", .medium: "-Medium"][weight] ?? "")
        return UIFont(name: name, size: size) ?? .systemFont(ofSize: size, weight: weight)
    }

    /// One line, a little smaller when it is too long and then cut with an ellipsis, or as many as the box holds with `wraps`.
    func text(_ string: String, _ box: CGRect, size: CGFloat, weight: UIFont.Weight = .regular, color: UIColor = Ink.text,
              align: NSTextAlignment = .left, wraps: Bool = false) {
        let fit = wraps ? 1 : min(1, max(0.8, box.width / max(1, Self.width(string, size: size, weight: weight))))
        attributed(string, size * fit, weight, color, align, wraps)
            .draw(with: box, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
    }

    /// The text at the left of the page, under what is there.
    func paragraph(_ string: String, size: CGFloat, weight: UIFont.Weight = .regular, color: UIColor = Ink.text, after: CGFloat = 4) {
        let text = attributed(string, size, weight, color, .left, true)
        let height = text.boundingRect(with: CGSize(width: width, height: 400), options: .usesLineFragmentOrigin, context: nil).height.rounded(.up)
        need(height)
        text.draw(with: CGRect(x: left, y: y, width: width, height: height), options: .usesLineFragmentOrigin, context: nil)
        y += height + after
    }

    static func width(_ string: String, size: CGFloat, weight: UIFont.Weight = .regular) -> CGFloat {
        (spaced(string) as NSString).size(withAttributes: [.font: font(size, weight)]).width.rounded(.up)
    }

    /// The font has no thin spaces, which French puts in "12 459": they would have no width.
    private static func spaced(_ string: String) -> String {
        string.replacingOccurrences(of: "\u{202F}", with: "\u{A0}").replacingOccurrences(of: "\u{2009}", with: "\u{A0}")
    }

    private func attributed(_ string: String, _ size: CGFloat, _ weight: UIFont.Weight, _ color: UIColor, _ align: NSTextAlignment, _ wraps: Bool) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.alignment = align
        style.lineBreakMode = wraps ? .byWordWrapping : .byTruncatingTail
        return NSAttributedString(string: Self.spaced(string), attributes: [.font: Self.font(size, weight), .foregroundColor: color, .paragraphStyle: style])
    }

    func line(_ from: CGPoint, _ to: CGPoint, color: UIColor = Ink.line, width: CGFloat = 0.5, dash: [CGFloat] = []) {
        cg.saveGState()
        cg.setStrokeColor(color.cgColor)
        cg.setLineWidth(width)
        if !dash.isEmpty { cg.setLineDash(phase: 0, lengths: dash) }
        cg.move(to: from)
        cg.addLine(to: to)
        cg.strokePath()
        cg.restoreGState()
    }

    func fill(_ box: CGRect, _ color: UIColor, radius: CGFloat = 0) {
        cg.setFillColor(color.cgColor)
        let radius = min(radius, box.width / 2, box.height / 2)
        if radius > 0 { cg.addPath(CGPath(roundedRect: box, cornerWidth: radius, cornerHeight: radius, transform: nil)); cg.fillPath() } else { cg.fill(box) }
    }

    func heading(_ string: String, color: UIColor = Ink.accent, room: CGFloat = 120) {
        need(room)
        if !isAtTop { y += 8 }
        text(string, CGRect(x: left, y: y, width: width, height: 18), size: 14, weight: .bold, color: color)
        y += 19
        line(CGPoint(x: left, y: y), CGPoint(x: right, y: y), color: color.withAlphaComponent(0.4), width: 0.8)
        y += 8
    }

    // MARK: - Tables

    struct Column {
        var title: String
        var width: CGFloat          // a share of the whole
        var align = NSTextAlignment.right
    }

    func table(_ columns: [Column], _ rows: [[String]], in box: (x: CGFloat, width: CGFloat)? = nil, size: CGFloat = 8.5, breaks: Bool = true) {
        let x = box?.x ?? left, room = box?.width ?? width, all = columns.map(\.width).reduce(0, +), height = size + 5.5
        func row(_ cells: [String], _ weight: UIFont.Weight, _ color: UIColor) {
            var place = x
            for (column, cell) in zip(columns, cells) {
                let share = room * column.width / all
                text(cell, CGRect(x: place + 2, y: y + 2, width: share - 4, height: height), size: size, weight: weight, color: color, align: column.align)
                place += share
            }
            y += height
            line(CGPoint(x: x, y: y), CGPoint(x: x + room, y: y))
        }
        func titles() { row(columns.map(\.title), .semibold, Ink.second) }
        if breaks { need(height * 3) }
        titles()
        for cells in rows {
            if breaks, y + height > bottom { newPage(); titles() }
            row(cells, .regular, Ink.text)
        }
    }
}
