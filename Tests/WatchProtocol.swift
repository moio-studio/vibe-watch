import Foundation
import WatchCore

@main
struct WatchProtocolChecks {
    static func main() {
        precondition(WatchProtocol.decode(Data("B1:1".utf8)) == .gesture(.button1Tap))
        precondition(WatchProtocol.decode(Data("B1:2\n".utf8)) == .gesture(.button1Double))
        precondition(WatchProtocol.decode(Data("B2:1\r\n".utf8)) == .gesture(.button2Tap))
        precondition(WatchProtocol.decode(Data("B2:2".utf8)) == .gesture(.button2Double))
        precondition(WatchProtocol.decode(Data("BAT:87".utf8)) == .battery(87))
        precondition(WatchProtocol.decode(Data("BAT:0".utf8)) == .battery(0))
        precondition(WatchProtocol.decode(Data("BAT:100".utf8)) == .battery(100))
        precondition(WatchProtocol.decode(Data("BAT:101".utf8)) == nil)
        precondition(WatchProtocol.decode(Data("BAT:-5".utf8)) == nil)
        precondition(WatchProtocol.decode(Data("B3:1".utf8)) == nil)
        precondition(WatchProtocol.decode(Data("garbage".utf8)) == nil)
        precondition(WatchProtocol.decode(Data([0xff, 0xfe])) == nil)

        precondition(WatchProtocol.sanitizeLegend("Cmd+Z") == "Cmd+Z")
        precondition(WatchProtocol.sanitizeLegend("⌘Z") == "Z")
        precondition(WatchProtocol.sanitizeLegend("12345678901234567890") == "12345678901234")
        precondition(WatchProtocol.sanitizeLegend("   ") == "-")

        var bindings = Bindings()
        bindings.setEnabled(false, for: .button1Double)
        let lines = WatchProtocol.encodeLegends(bindings, status: "READY") { shortcut in
            shortcut == .fnDouble ? "fn x2" : "KEY\(shortcut.key)"
        }
        precondition(lines == [
            "B1T=fn x2",
            "B1D=Off",
            "B2T=KEY36",
            "B2D=KEY6",
            "ST=READY",
        ])

        precondition(WatchProtocol.encodeFlash(.button1Tap, sent: true) == "FL=B1:1:ok")
        precondition(WatchProtocol.encodeFlash(.button2Double, sent: false) == "FL=B2:2:skip")

        let chunks20 = WatchProtocol.chunkLines(lines, maxBytes: 20)
        precondition(chunks20.count >= 3)
        precondition(chunks20.allSatisfy { $0.count <= 20 })
        let reassembled = chunks20.compactMap { String(data: $0, encoding: .utf8) }.joined()
        precondition(reassembled == lines.joined(separator: "\n") + "\n")

        let chunks185 = WatchProtocol.chunkLines(lines, maxBytes: 185)
        precondition(chunks185.count == 1)

        print("WatchProtocol passed: decode, battery, sanitize, legend encoding, flash, MTU chunking")
    }
}
