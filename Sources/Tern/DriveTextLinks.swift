import AppKit
import FigCodec

/// Test commands for links in texts.
/// linksee : what the pointer shows, the card while typing, and what was opened. linkset <address or name> : gives the text or the selected letters a link. Name goes to the layer of that name.
/// linkcard follow | edit : presses in the card. leaving : asks again before the browser opens. answer <button> : what the next question gets.
extension Driver {
  static var opened: [String] = []     // web addresses hidden runs would have opened
  func linkLine(_ w: [String]) {
    let e = editor, rest = w.dropFirst().joined(separator: " ")
    switch w[0] {
    case "linkset":
      if rest.contains(":") || rest.contains(".") { if let c = e.link(typed: rest) { e.textPanel?.change(c) } }
      else if let g = e.engine, let p = e.canvas.page { func find(_ n: Node) -> Node? { n.p.name == rest ? n : n.children.lazy.compactMap(find).first }
        if let n = g.sync({ find(p) }), let u = e.url, let l = LayerLink(file: u.standardizedFileURL.path, layer: n.p.guid).url, let c = e.link(typed: l.absoluteString) { e.textPanel?.change(c) } else { log += "   no layer \(rest)\n" } }
    case "linkcard": rest == "edit" ? e.texting?.card?.edit() : e.texting?.card?.follow()
    case "leaving": Prefs.leaves = false
    case "answer": Sheet.answers.append(rest)
    default: let c = e.texting?.card.flatMap { $0.isHidden ? nil : $0 }
      log += "   points at \(e.linkShown.map { e.linkName($0.spot.goal) } ?? "no link"), card \(c?.spot.map { e.linkName($0.goal) } ?? "none") \(c.map { "\(Int($0.frame.minX)),\(Int($0.frame.minY)) \(Int($0.frame.width)) wide" } ?? ""), opened \(Self.opened), asked \(Sheet.asked)\n" } }
}
