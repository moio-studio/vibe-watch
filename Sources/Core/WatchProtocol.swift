import Foundation

public enum WatchProtocol {
    public static let advertisedName = "Vibe Watch"
    public static let serviceUUID = "7b8f0001-4c2a-4f38-9a6e-566962655761"
    public static let notifyUUID = "7b8f0002-4c2a-4f38-9a6e-566962655761"
    public static let writeUUID = "7b8f0003-4c2a-4f38-9a6e-566962655761"

    public enum IncomingEvent: Equatable, Sendable {
        case gesture(TapAction)
        case battery(Int)
    }

    public static func decode(_ data: Data) -> IncomingEvent? {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        return decode(text)
    }

    public static func decode(_ raw: String) -> IncomingEvent? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        switch trimmed {
        case "B1:1": return .gesture(.button1Tap)
        case "B1:2": return .gesture(.button1Double)
        case "B2:1": return .gesture(.button2Tap)
        case "B2:2": return .gesture(.button2Double)
        default:
            if trimmed.hasPrefix("BAT:"), let pct = Int(trimmed.dropFirst(4)), (0...100).contains(pct) {
                return .battery(pct)
            }
            return nil
        }
    }

    /// Sanitizes legend text to printable ASCII (max 14 chars) so the watch bitmap font stays legible.
    public static func sanitizeLegend(_ raw: String, maxLength: Int = 14) -> String {
        var result = ""
        for scalar in raw.unicodeScalars {
            if scalar.value >= 0x20 && scalar.value <= 0x7E {
                result.unicodeScalars.append(scalar)
            } else {
                result.append(" ")
            }
            if result.count >= maxLength { break }
        }
        let cleaned = result.trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? "-" : cleaned
    }

    public static func encodeLegends(
        _ bindings: Bindings,
        status: String,
        labelFor: (Shortcut) -> String
    ) -> [String] {
        var lines: [String] = []
        for action in TapAction.allCases {
            let label = bindings.enabled(action) ? sanitizeLegend(labelFor(bindings[action])) : "Off"
            lines.append("\(action.legendKey)=\(label)")
        }
        lines.append("ST=\(sanitizeLegend(status, maxLength: 10))")
        return lines
    }

    public static func encodeFlash(_ action: TapAction, sent: Bool) -> String {
        "FL=\(action.wireCode):\(sent ? "ok" : "skip")"
    }

    /// Packs newline-delimited protocol lines into MTU-safe chunks.
    public static func chunkLines(_ lines: [String], maxBytes: Int) -> [Data] {
        let limit = max(20, maxBytes)
        var chunks: [Data] = []
        var current = ""
        for line in lines {
            let entry = line + "\n"
            if !current.isEmpty && (current.utf8.count + entry.utf8.count) > limit {
                chunks.append(Data(current.utf8))
                current = ""
            }
            if entry.utf8.count > limit {
                // Trim overly long single line while preserving newline terminator
                var trimmed = String(line.utf8.prefix(limit - 1)) ?? ""
                trimmed.append("\n")
                chunks.append(Data(trimmed.utf8))
            } else {
                current.append(entry)
            }
        }
        if !current.isEmpty {
            chunks.append(Data(current.utf8))
        }
        return chunks
    }
}
