import AgentKit
import FigCodec
import Foundation

/// Tools for what people do by hand on the canvas: locking, spacing, pasting a drawing, swapping paints.
extension AgentEdits {
  func handling(_ g: Engine, _ tool: String, _ a: JSON, _ made: [Int: (Node, Int)], _ steps: inout [Touch], _ dirty: inout CGRect) throws -> Outcome? {
    let s = g.scene; func num(_ k: String) -> CGFloat? { (a[k] as? NSNumber).map { CGFloat($0.doubleValue) } }
    func said<T>(_ f: () throws -> T) throws -> T { do { return try f() } catch let r as Refusal { throw AgentRefusal(r.message + ".") } }
    func layer(_ id: String) throws -> (Node, Int) { let (n, page) = try live(g, id, made, inside: tool == "swap_fill_and_stroke"); guard n.p.type != "CANVAS" else { throw AgentRefusal("That is a page, not a layer.") }; guard !s.isGone(n.index) else { throw AgentRefusal("That layer has been deleted.") }; return (n, page) }
    func note(_ st: Step, _ n: Node, _ page: Int, list: Bool = false) { let l = st.changed + st.parents.map(\.node); steps.append(Touch(node: n, page: page, list: list, along: l)); for k in l { mark(k, page, &dirty) }; left(st, page, &dirty) }
    switch tool {
    case "set_locked":
      let (n, page) = try layer(a["id"] as? String ?? ""); try said { note(try s.change([(n, [.look(.pinned(a["locked"] as? Bool ?? true))])]), n, page) }; return Outcome(node: n, page: page, steps: [])
    case "swap_fill_and_stroke":
      let (n, page) = try layer(a["id"] as? String ?? ""); mark(n, page, &dirty); try said { note(try s.swapPaints([n]), n, page) }; mark(n, page, &dirty); return Outcome(node: n, page: page, steps: [])
    case "resize_layer" where a["keep_contents"] as? Bool == true:
      let (n, page) = try layer(a["id"] as? String ?? ""); guard num("width") != nil || num("height") != nil else { throw AgentRefusal("Give width, height or both.") }
      guard s.canStay(n), editor.canvas.canResize(n), Scene.straight(n.toPage) else { throw AgentRefusal("keep_contents is for upright frames without auto layout.") }; var f = n.pageFrame; f.size = CGSize(width: num("width") ?? f.width, height: num("height") ?? f.height)
      mark(n, page, &dirty); try said { note(try s.resizeAlone(n, to: f), n, page) }; mark(n, page, &dirty); return Outcome(node: n, page: page, steps: [])
    case "space_layers":
      let l = try (a["ids"] as? [String] ?? []).map(layer); guard let page = l.first?.1, l.allSatisfy({ $0.1 == page }), Set(l.map { ObjectIdentifier($0.0) }).count == l.count else { throw AgentRefusal("Give two or more different layers of one page.") }
      let n = l.map(\.0), x = num("across"), y = num("down"), tidy = a["tidy"] as? Bool == true; guard !tidy || x == nil && y == nil else { throw AgentRefusal("Give gaps, or tidy.") }; guard tidy || x != nil || y != nil else { throw AgentRefusal("Give across, down or tidy.") }
      let from = n.map(\.pageFrame), to: [CGRect]; if n.contains(where: s.seated) { throw AgentRefusal("Auto layout decides where these go. Use set_auto_layout to change the gap.") }
      if tidy { to = Spacing.tidied(from) } else { guard let q = Spacing(from), x == nil || q.across, y == nil || q.down else { throw AgentRefusal("These layers are not in a row, a column or a grid that way. Use tidy first.") }; to = q.spaced(across: x, down: y) }
      for k in n { mark(k, page, &dirty) }; try said { note(try s.settle(n, from: from, to: to), n[0], page) }; for k in n { mark(k, page, &dirty) }
      var o = Outcome(node: nil, page: page, steps: []); o.more = ["ids": n.map(s.id)]; return o
    case "create_from_svg":
      let d = try said { try SVGDrawing(a["svg"] as? String ?? "") }
      let home = editor.canvas.page.map { s.id($0) } ?? "", (parent, page) = try live(g, a["parent"] as? String ?? home, made); if let why = s.unfit(for: parent) { throw AgentRefusal(why + ".") }
      let n = try said { try s.adding(to: parent) { let n = try said { try s.place(d, at: .zero, in: parent, g.archive).1 }; if !s.seated(n) { try s.edit(n, .move(CGPoint(x: num("x") ?? 0, y: num("y") ?? 0))) }; return n } }
      mark(parent.arranges ? parent : nil, page, &dirty); steps.append(Touch(node: n, page: page, list: true, along: parent.arranges ? [parent] + parent.children : []))
      if let t = a["name"] as? String { try s.edit(n, .rename(t.replacingOccurrences(of: "\0", with: ""))) }; mark(n, page, &dirty)
      var o = Outcome(node: n, page: page, steps: []); if !d.skipped.isEmpty { o.notes.append("Left out: \(d.skipped.sorted().joined(separator: ", ")).") }; return o
    default: return nil } }
}
