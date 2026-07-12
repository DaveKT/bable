import Foundation

/// Timestamp parsing/formatting shared by the XML formats (GPX, KML, TCX).
enum GPSTime {
    private static let whole = Date.ISO8601FormatStyle(includingFractionalSeconds: false)
    private static let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    static func parse(_ string: String) -> Date? {
        let s = string.trimmingCharacters(in: .whitespacesAndNewlines)
        return (try? whole.parse(s)) ?? (try? fractional.parse(s))
    }

    static func format(_ date: Date) -> String {
        whole.format(date)
    }
}

/// Minimal indentation-aware XML string builder for the writers.
/// Foundation's XMLDocument is macOS-only, so we build by hand to keep
/// BableCore portable to iOS.
struct XMLBuilder {
    private(set) var text: String
    private var indent = 0

    init(root: String, attributes: [(String, String)] = []) {
        text = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        let attrs = attributes.map { " \($0.0)=\"\(XMLBuilder.escape($0.1))\"" }.joined()
        text += "<\(root)\(attrs)>\n"
        indent = 1
    }

    static func escape(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count)
        for c in s {
            switch c {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            default: out.append(c)
            }
        }
        return out
    }

    private var pad: String { String(repeating: "  ", count: indent) }

    mutating func open(_ name: String, attributes: [(String, String)] = []) {
        let attrs = attributes.map { " \($0.0)=\"\(XMLBuilder.escape($0.1))\"" }.joined()
        text += "\(pad)<\(name)\(attrs)>\n"
        indent += 1
    }

    mutating func close(_ name: String) {
        indent -= 1
        text += "\(pad)</\(name)>\n"
    }

    mutating func element(_ name: String, _ value: String, attributes: [(String, String)] = []) {
        let attrs = attributes.map { " \($0.0)=\"\(XMLBuilder.escape($0.1))\"" }.joined()
        text += "\(pad)<\(name)\(attrs)>\(XMLBuilder.escape(value))</\(name)>\n"
    }

    /// Emits `<name>value</name>` only when value is non-nil.
    mutating func elementIfPresent(_ name: String, _ value: String?) {
        if let value { element(name, value) }
    }

    mutating func finish(root: String) -> Data {
        text += "</\(root)>\n"
        return Data(text.utf8)
    }
}

/// Formats coordinates and other decimals the way GPS interchange formats
/// expect: plain decimal notation, no locale, no exponent.
enum GPSNumber {
    static func coordinate(_ v: Double) -> String {
        String(format: "%.7f", locale: nil, v)
    }

    static func elevation(_ v: Double) -> String {
        // Trim trailing zeros so round numbers stay compact.
        var s = String(format: "%.3f", locale: nil, v)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s
    }
}
