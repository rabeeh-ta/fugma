import AppKit
import FigCodec

extension Editor {
  /// The name of a layer as lists and the canvas show it. A variant is called by its values: "You can only see this syntax when you try to rename a variant", which is Property=Value:
  /// https://help.figma.com/hc/en-us/articles/360056440594
  static func shown(name n: Node) -> String {
    let s = n.p.name ?? ""; guard n.p.type == "SYMBOL", s.contains("="), let p = n.parent, p.p.type == "FRAME", (p.ready ?? []).allSatisfy({ $0.p.type == "SYMBOL" }) else { return s }
    let l = s.components(separatedBy: ",").map { $0.components(separatedBy: "=") }; guard l.allSatisfy({ $0.count == 2 }) else { return s }; return l.map { $0[1].trimmingCharacters(in: .whitespaces) }.joined(separator: ", ") }
}
