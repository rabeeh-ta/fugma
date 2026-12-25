import AppKit
import FigCodec

/// Test commands for the limits of a size.
/// limits : the red lines that are on the canvas. limits over W : rests on that letter. limits off. limits tap H : presses the letter. limits fields : the fields under the size.
extension Driver {
  func limitLine(_ w: [String]) {
    func all(_ v: NSView) -> [NSView] { v.subviews.flatMap { [$0] + all($0) } }; let e = editor, marks = e.window.contentView.map(all)?.compactMap { $0 as? LimitMark } ?? []
    func field(_ s: String) -> Field? { e.window.contentView.map(all)?.compactMap { $0 as? Field }.first { $0.caption == s } }
    let name = w.dropFirst(2).joined(separator: " ")
    switch w.count > 1 ? w[1] : "" {
    case "over": if let f = field(name), let m = marks.first(where: { $0.superview === f }) { m.over(true) } else { log += "   no mark on \(name)\n" }
    case "off": marks.forEach { $0.over(false) }
    case "tap": if let t = field(name)?.tapped { t() } else { log += "   nothing on \(name)\n" }
    case "menu": let q = name.split(separator: "|").map(String.init); if let m = field(q[0])?.options?().first(where: { $0.title == q[1] }) { m.run() } else { log += "   no entry \(name): \(field(q[0])?.options?().map(\.title) ?? [])\n" }     // limits menu W|Add max width…
    case "set": let q = name.split(separator: "|").map(String.init); if let f = field(q[0]) { if f.special?(q[1]) != true { f.commit(q[1]) } } else { log += "   no field \(name)\n" }     // limits set Max W|200
    case "fields": log += "   fields " + ["Min W", "Max W", "Min H", "Max H"].compactMap { c in field(c).map { "\(c)=\($0.value)" } }.joined(separator: ", ") + "\n"
    default: log += "   lines \(e.hands.limits.shown.isEmpty ? "none" : e.hands.limits.shown.joined(separator: "; ")), text box \(e.texting.map { "\(Int($0.drawn.width)) x \(Int($0.drawn.height))" } ?? "-"), frame \(e.texting?.node?.parent.flatMap(\.p.size).map { "\(Int($0.width)) x \(Int($0.height))" } ?? "-")\n" } }
}
