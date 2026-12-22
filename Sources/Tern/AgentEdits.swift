import AppKit
import AgentKit
import FigCodec

/// Applies an agent's changes on the main thread, with the same document edits and the same undo history as a person's.
final class AgentEdits {
  static let readOnly = "Tern is set to Read only, so nothing was changed. Only the person can allow changes: in Tern's menu bar, choose Agent Access, then Read and write."
  unowned let agents: Agents
  private var editor: Editor { agents.editor }
  /// Layers on pages the person isn't looking at. Dropped when they change page, as their undo history is.
  private var others: [Int: Node] = [:], home: Node?
  init(_ a: Agents) { agents = a }

  /// Undoes one change and returns the way to redo it.
  private final class Step { let node: Node, page: Int, list: Bool, back: (Scene) throws -> Step
    /// Layers that moved along, such as the frames around a text that got longer.
    var along: [Node] = []
    init(_ n: Node, _ p: Int, list: Bool = false, _ b: @escaping (Scene) throws -> Step) { node = n; page = p; self.list = list; back = b } }
  /// A change that keeps the frames around it in order.
  private func whole(_ n: Node, _ p: Int, _ s: FigCodec.Step) -> Step {
    let q = Step(n, p, list: !s.parents.isEmpty) { [unowned self] scene in whole(n, p, scene.revert(s)) }; q.along = s.changed + s.parents.map(\.node); return q }
  private func edited(_ n: Node, _ p: Int, _ old: Snapshot) -> Step { Step(n, p) { [unowned self] s in let now = s.state(n); s.restore(n, old); return edited(n, p, now) } }
  private func added(_ n: Node, _ p: Int) -> Step { Step(n, p, list: true) { [unowned self] s in removed(n, p, try s.remove(n)) } }
  private func removed(_ n: Node, _ p: Int, _ old: Scene.Removed) -> Step { Step(n, p, list: true) { [unowned self] s in s.putBack(n, old); return added(n, p) } }
  private func moved(_ n: Node, _ p: Int, _ old: (order: String, bytes: Data?)) -> Step { Step(n, p, list: true) { [unowned self] s in moved(n, p, s.setOrder(n, old)) } }

  private static let verbs = ["move_layer": "Move", "resize_layer": "Resize", "rotate_layer": "Rotate", "flip_layer": "Flip", "set_opacity": "Opacity", "set_visible": "Show or Hide", "rename_layer": "Rename", "set_text": "Text", "set_fill": "Fill", "set_stroke": "Stroke", "set_corner_radius": "Corner Radius", "create_layer": "Add Layer", "duplicate_layer": "Duplicate", "delete_layer": "Delete", "reorder_layer": "Reorder"]

  /// Waits for a moment when the person isn't dragging and the drawing thread has let go, then runs `f` on the main thread.
  private func change<T>(_ g: Engine, _ f: @escaping () -> T) throws -> T {
    let end = Date().addingTimeInterval(10)
    while true {
      let (same, ready) = DispatchQueue.main.sync { (editor.engine === g, editor.complete && editor.texting == nil && !(NSApp.isActive && NSEvent.pressedMouseButtons != 0)) }
      guard same else { throw AgentRefusal("The person closed that file or switched to another. Nothing was changed.") }
      if ready { break }
      if Date() > end { throw AgentRefusal("Tern is still loading this page, or the person is dragging or typing. Nothing was changed. Try again in a moment.") }
      usleep(30_000)
    }
    // Without this the main thread could wait for a tile to finish drawing, which people feel as a stutter.
    let quiet = DispatchSemaphore(value: 0), done = DispatchSemaphore(value: 0)
    g.run(urgent: true) { g.access.unlock(); quiet.signal(); _ = done.wait(timeout: .now() + 2); g.access.lock() }
    _ = quiet.wait(timeout: .now() + 3); defer { done.signal() }
    return DispatchQueue.main.sync(execute: f)
  }

  func run(_ a: Agent, _ g: Engine, _ tool: String, _ args: JSON) throws -> JSON {
    let list: [(String, JSON)] = tool == "batch" ? (args["edits"] as? [JSON] ?? []).map { ($0["tool"] as? String ?? "", $0["arguments"] as? JSON ?? [:]) } : [(tool, args)], many = tool == "batch"
    if many { for (i, e) in list.enumerated() { guard let t = Tool.named[e.0], Tool.batchable.contains(e.0) else { throw AgentRefusal("Edit \(i) uses \(e.0.prefix(60)), which can't go in a batch. Nothing was changed.") }
      if e.1["file"] != nil { throw AgentRefusal("Edit \(i): pass file once, next to edits. Nothing was changed.") }
      if let p = problem(e.1, t.schema) { throw AgentRefusal("Edit \(i) (\(e.0)): \(p). Nothing was changed.") } } }
    let r: Result<JSON, AgentRefusal> = try change(g) { [self] in
      guard editor.engine === g else { return .failure(AgentRefusal("The person closed that file or switched to another. Nothing was changed.")) }
      guard Access.current == .write else { return .failure(AgentRefusal(Access.current == .off ? Access.refusal : Self.readOnly)) }     // it may have changed while waiting
      return apply(a, g, list, many: many) }
    return Wire.text(String(decoding: Wire.encode(try r.get()), as: UTF8.self))
  }

  private struct Outcome { var node: Node?, page: Int, steps: [Step], notes: [String] = [], gone = false }

  private func apply(_ a: Agent, _ g: Engine, _ list: [(String, JSON)], many: Bool) -> Result<JSON, AgentRefusal> {
    editor.endTrial()
    if home !== editor.canvas.page { others = [:]; home = editor.canvas.page }
    var steps: [Step] = [], results: [JSON] = [], made: [Int: (Node, Int)] = [:], dirty = CGRect.null, touched: [(Node, Int)] = []
    let failed = g.sync { () -> AgentRefusal? in
      for (i, e) in list.enumerated() {
        do {
          let o = try one(g, e.0, e.1, made, &steps, &dirty)
          if let n = o.node { if e.0 == "create_layer" || e.0 == "duplicate_layer" { made[i] = (n, o.page) }; if !o.gone { touched.append((n, o.page)) } }
          var r: JSON = [:]
          if let n = o.node { r["id"] = g.scene.id(n); if o.gone { r["deleted"] = true } else { let t = n.p.transform ?? .identity, s = n.p.size ?? .zero; r["name"] = n.p.name ?? ""; r["x"] = tidy(t.tx); r["y"] = tidy(t.ty); r["width"] = tidy(s.width); r["height"] = tidy(s.height) } }
          if !o.notes.isEmpty { r["note"] = o.notes.joined(separator: " ") }
          results.append(r)
        } catch {
          for s in steps.reversed() { _ = try? s.back(g.scene) }
          let why = (error as? AgentRefusal)?.text ?? "Tern couldn't make this change (\(error))."
          return AgentRefusal(many ? "Edit \(i) (\(e.0)) failed: \(why) Nothing was changed, including the edits before it." : why + " Nothing was changed.") }
      }
      return nil }
    if let failed { settle(steps, dirty); return .failure(failed) }
    if !steps.isEmpty {
      let what = many ? (list.count == 1 ? "1 Change" : "\(list.count) Changes") : Self.verbs[list[0].0] ?? "Change"
      alone { record(steps, "\(what) by \(a.name)") }; settle(steps, dirty) }
    let here = touched.last?.1 ?? editor.pageIndex, boxes = g.sync { touched.filter { $0.1 == here && !g.scene.isGone($0.0.index) }.map { $0.0.pageFrame } }
    let name = touched.last?.0.p.name ?? ""
    agents.show(a, many ? "Made \(list.count) changes" : (Self.verbs[list[0].0] ?? "Change") + (name.isEmpty ? "" : ": “\(name)”"), page: here, boxes)
    return .success(many ? ["edits": results, "undo": "one step"] : results.first ?? [:])
  }

  /// Keeps an agent's change out of any undo step the person has open.
  private func alone(_ f: () -> Void) {
    let u = editor.undo; guard !u.isUndoing, !u.isRedoing else { f(); return }
    while u.groupingLevel > 0 { u.endUndoGrouping() }
    u.groupsByEvent = false; u.beginUndoGrouping(); f(); u.endUndoGrouping(); u.groupsByEvent = true
  }
  private func record(_ steps: [Step], _ name: String) {
    editor.undo.registerUndo(withTarget: editor) { [weak self] ed in
      guard let self, let g = ed.engine else { return }
      var back: [Step] = [], dirty = CGRect.null
      g.sync { for s in steps.reversed() { ([s.node] + s.along).forEach { self.mark($0, s.page, &dirty) }; if let r = try? s.back(g.scene) { back.append(r) }; ([s.node] + s.along).forEach { self.mark($0, s.page, &dirty) } } }
      self.record(back, name); self.settle(back, dirty) }
    editor.undo.setActionName(name)
  }
  private func mark(_ n: Node, _ page: Int, _ r: inout CGRect) { if page == editor.pageIndex, n.p.type != "CANVAS" { let a = n.extent.applying(n.toPage); r = r.union(editor.engine?.painter.affected(a) ?? a) } }

  // Bringing the window up to date without moving anything the person is using
  private var rows: [Node] = [], structure = false, waiting = false, stale = false
  private func settle(_ steps: [Step], _ dirty: CGRect) {
    let e = editor; e.unsaved = e.exported || (e.engine?.scene.doc.hasChanges ?? false); e.window.isDocumentEdited = e.unsaved
    let mine = steps.filter { $0.page == e.pageIndex }
    if let g = e.engine, e.canvas.selection.contains(where: { g.scene.isGone($0.index) }) { e.canvas.select(e.canvas.selection.filter { !g.scene.isGone($0.index) }); e.fill(e.canvas.selected) }
    if !dirty.isNull { e.canvas.invalidate(dirty) }
    e.canvas.drawSelection(); e.showStatus()
    rows += mine.map(\.node) + mine.flatMap(\.along); if mine.contains(where: \.list) { structure = true }
    if mine.contains(where: { s in e.canvas.selection.contains { k in k === s.node || s.along.contains { $0 === k } } }) { stale = true }
    if !waiting, structure || stale || !rows.isEmpty { waiting = true; later() }
  }
  private func later(_ tries: Int = 0) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [self] in
      let e = editor; guard let g = e.engine, e.ready else { rows = []; structure = false; stale = false; waiting = false; return }
      if structure || !rows.isEmpty {
        if tries < 20, !g.access.try() { later(tries + 1); return } else if tries >= 20 { g.access.lock() }
        defer { g.access.unlock() }
        if structure {
          let was = e.quiet, view = e.layers.enclosingScrollView?.contentView.bounds.origin; e.quiet = true
          if e.found != nil { e.find(e.search.value) } else { e.layers.reloadData(); e.showCount() }
          let r = IndexSet(e.canvas.selection.map { e.layers.row(forItem: $0) }.filter { $0 >= 0 })
          if !r.isEmpty { e.layers.selectRowIndexes(r, byExtendingSelection: false) } else { e.layers.deselectAll(nil) }
          if let view, let s = e.layers.enclosingScrollView { s.contentView.scroll(to: view); s.reflectScrolledClipView(s.contentView) }
          e.quiet = was
        } else { var seen = Set<ObjectIdentifier>(); for n in rows where seen.insert(ObjectIdentifier(n)).inserted { if e.layers.row(forItem: n) >= 0 { e.layers.reloadItem(n) } } }
        rows = []; structure = false
      }
      waiting = false; if stale { inspector() }
    }
  }
  /// Rebuilds the properties of the selected layer, unless the person is typing in them.
  private func inspector() {
    let e = editor, f = e.window.firstResponder
    if f is NSText || (f as? NSView)?.isDescendant(of: e.extra) == true { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [self] in if stale { inspector() } }; return }
    stale = false; e.fill(e.canvas.selected)
  }

  // Finding layers. Main thread, holding the document.
  private func live(_ g: Engine, _ id: String, _ made: [Int: (Node, Int)], view: Bool = false) throws -> (Node, Int) {
    if id.hasPrefix("$") { guard let k = Int(id.dropFirst()), let n = made[k] else { throw AgentRefusal("\(id.prefix(20)) does not point to a layer made earlier in this batch.") }; return n }
    let steps = id.hasPrefix("I") ? id.dropFirst().split(separator: ";", omittingEmptySubsequences: false).map(String.init) : [id]
    if steps.count > 1, !view { throw AgentRefusal("Layer \(id.prefix(80)) is inside a component instance, so it can't be changed. Change the main component, or the instance itself.") }
    guard let i = Scene.guid(steps[0]).flatMap(g.scene.position), let (chain, page) = g.scene.climb(i) else { throw AgentRefusal("There is no layer \(id.prefix(80)). It may have been deleted.") }
    if page != editor.pageIndex, others[page] == nil { others[page] = try g.scene.page(page) }
    guard var n = page == editor.pageIndex ? editor.canvas.page : others[page] else { throw AgentRefusal("That page isn't ready yet.") }
    for k in chain.reversed().dropFirst() { guard let next = n.children.first(where: { $0.index == k }) else { throw AgentRefusal("Layer \(id.prefix(80)) could not be reached.") }; n = next }
    for s in steps.dropFirst() {
      var q = n.children, k = 0, hit: Node?; let want = Scene.guid(s)
      while k < q.count, k < 20_000 { let x = q[k]; k += 1; if g.scene.guid(of: x.index) == want { hit = x; break }; if x.p.type != "INSTANCE" { q += x.children } }
      guard let hit else { throw AgentRefusal("There is no layer \(id.prefix(80)).") }; n = hit }
    return (n, page)
  }
  private func hex(_ s: String) throws -> [CGFloat] {
    guard let c = ColorField.parse(s)?.usingColorSpace(.sRGB) else { throw AgentRefusal("\"\(s.prefix(30))\" is not a hex colour such as #1A73E8.") }; return [c.redComponent, c.greenComponent, c.blueComponent] }

  /// Makes one change. Steps are added as they happen, so a failure part way can be taken back.
  private func one(_ g: Engine, _ tool: String, _ a: JSON, _ made: [Int: (Node, Int)], _ steps: inout [Step], _ dirty: inout CGRect) throws -> Outcome {
    let s = g.scene
    func num(_ k: String) -> CGFloat? { (a[k] as? NSNumber).map { CGFloat($0.doubleValue) } }
    if tool == "create_layer" {
      let here = Scene.name(s.guid(of: s.pages[editor.pageIndex])), (parent, page) = try live(g, a["parent"] as? String ?? here, made), kind = parent.p.type ?? ""
      guard kind == "CANVAS" || ["FRAME", "SECTION"].contains(kind) && (parent.p.stack ?? 0) == 0 && parent.p.resizeToFit != true else { throw AgentRefusal("New layers can go on a page, or in a frame or section that isn't a group and doesn't use auto layout.") }
      let type = a["type"] as? String ?? "", color = try (a["color"] as? String).map(hex), name = a["name"] as? String ?? ["FRAME": "Frame", "ELLIPSE": "Ellipse"][type] ?? "Rectangle"
      let n = try s.create(type == "RECTANGLE" ? "ROUNDED_RECTANGLE" : type, name: name, in: parent, frame: CGRect(x: num("x") ?? 0, y: num("y") ?? 0, width: num("width") ?? 100, height: num("height") ?? 100))
      steps.append(added(n, page)); if let color { steps.append(edited(n, page, try s.edit(n, .paint(.fills, .color(0, color))))) }
      mark(n, page, &dirty); return Outcome(node: n, page: page, steps: steps)
    }
    let (n, page) = try live(g, a["id"] as? String ?? "", made), t = n.p.transform ?? .identity, size = n.p.size ?? .zero, type = n.p.type ?? ""
    guard type != "CANVAS" else { throw AgentRefusal("That is a page. Pages can't be changed yet.") }
    guard !s.isGone(n.index) else { throw AgentRefusal("That layer has been deleted.") }
    var out = Outcome(node: n, page: page, steps: [])
    let isBox = Painter.boxes.contains(type), stacked = (n.parent?.p.stack ?? 0) > 0
    mark(n, page, &dirty); defer { mark(n, page, &dirty) }
    func make(_ e: Edit) throws { steps.append(edited(n, page, try s.edit(n, e))) }
    /// For changes that others may have to make room for.
    func reflow(_ f: () throws -> FigCodec.Step) throws {
      do { let q = whole(n, page, try f()); steps.append(q); for k in q.along { mark(k, page, &dirty) }; if q.along.count > 1 { mark(n.parent ?? n, page, &dirty) } } catch let r as Refusal { throw AgentRefusal(r.message + ".") } }
    switch tool {
    case "move_layer":
      guard num("x") != nil || num("y") != nil else { throw AgentRefusal("Give x, y or both.") }
      if s.seated(n) { throw AgentRefusal("Its parent uses auto layout, which decides where it goes. Use reorder_layer to change its place.") }
      try reflow { try s.change([(n, [.move(CGPoint(x: num("x") ?? t.tx, y: num("y") ?? t.ty))])]) }
    case "resize_layer":
      guard num("width") != nil || num("height") != nil else { throw AgentRefusal("Give width, height or both.") }
      guard editor.canvas.canResize(n) else { throw AgentRefusal(n.p.stack == 3 ? "Frames that use a grid can't be resized yet." : n.p.resizeToFit == true ? "Groups can't be resized yet." : ["ROUNDED_RECTANGLE", "RECTANGLE", "FRAME", "ELLIPSE"].contains(type) ? "Rotated or flipped layers can't be resized yet." : "\(AgentReads.type(type)) layers can't be resized yet.") }
      try reflow { try s.change([(n, [.resize(CGSize(width: num("width") ?? size.width, height: num("height") ?? size.height))])]) }
    case "rotate_layer": try make(.transform(editor.turned(t, size, (num("degrees") ?? 0) - CGFloat(angle(t)))))
    case "flip_layer": let h = a["direction"] as? String == "horizontal"; try make(.transform(CGAffineTransform(a: h ? -1 : 1, b: 0, c: 0, d: h ? 1 : -1, tx: h ? size.width : 0, ty: h ? 0 : size.height).concatenating(t)))
    case "set_text":
      guard type == "TEXT" else { throw AgentRefusal("\(AgentReads.type(type)) layers have no text to change.") }
      var m = try s.textModel(n.index); if let why = m.untouchable { throw AgentRefusal(why + ".") }
      if !m.missingFonts.isEmpty { throw AgentRefusal("This text uses \(m.missingFonts.joined(separator: ", ")), which isn't installed on this Mac. Ask the person to install it, or to choose another font in Tern.") }
      // Letters that stay keep their own styles; new ones take the style they are next to.
      let new = Array((a["text"] as? String ?? "").replacingOccurrences(of: "\r\n", with: "\n").unicodeScalars), old = m.chars, head = zip(old, new).prefix { $0 == $1 }.count
      let tail = zip(old.dropFirst(head).reversed(), new.dropFirst(head).reversed()).prefix { $0 == $1 }.count, r = head..<(old.count - tail)
      guard !new.isEmpty else { throw AgentRefusal("Give some text. To remove the layer, use delete_layer.") }
      if r.isEmpty, new.count == old.count { out.notes.append("It already says that."); break }
      var part = String.UnicodeScalarView(); part.append(contentsOf: new[head..<(new.count - tail)])
      m.replace(r, with: String(part), style: m.ids.isEmpty ? 0 : m.ids[min(!r.isEmpty ? r.lowerBound : max(0, r.lowerBound - 1), m.ids.count - 1)])
      try reflow { try s.changeText(n) { try $0.write(n, m) } }
      if !stacked { out.notes.append("Only frames with auto layout grow with their text, so check a screenshot if the text got longer.") }
    case "set_opacity": try make(.opacity(num("opacity") ?? 1))
    case "set_visible": try reflow { try s.change([(n, [.visible(a["visible"] as? Bool ?? true)])]) }
    case "rename_layer": try make(.rename((a["name"] as? String ?? "").replacingOccurrences(of: "\0", with: "")))
    case "set_corner_radius":
      guard isBox, !["SECTION", "ELLIPSE"].contains(type) else { throw AgentRefusal("\(AgentReads.type(type)) layers don't have corners to round.") }
      try make(.radius(num("radius") ?? 0))
    case "set_fill", "set_stroke": try paint(n, type, tool == "set_fill" ? .fills : .strokes, a, isBox, make, &out)
    case "duplicate_layer":
      guard s.canCopy(n) else { throw AgentRefusal("Main components and sections, or layers holding them, can't be copied yet.") }
      if stacked { var c: [Node] = []; try reflow { let r = try s.duplicate([n], by: .zero); c = r.1; return r.0 }; out.node = c.first; break }
      let c = try s.duplicate(n, offset: CGPoint(x: num("dx") ?? 0, y: num("dy") ?? 0)); steps.append(added(c, page)); mark(c, page, &dirty); out.node = c
    case "delete_layer":
      if stacked, type != "SYMBOL" { try reflow { try s.delete([n]) } } else { steps.append(removed(n, page, try s.remove(n))) }; out.gone = true
      if type == "SYMBOL" { out.notes.append("That was a main component. Instances of it can no longer show their contents.") }
    case "reorder_layer":
      let to = a["to"] as? String ?? ""
      if stacked { let was = n.parent?.children.firstIndex { $0 === n }; try reflow { try s.reorder([n], up: to == "front" || to == "forward", all: to == "front" || to == "back") }
        out.notes.append(n.parent?.children.firstIndex { $0 === n } == was ? "It was already there." : "Its parent uses auto layout, so this also moved it."); break }
      if let old = try s.reorder(n, up: to == "front" || to == "forward", all: to == "front" || to == "back") { steps.append(moved(n, page, old)) } else { out.notes.append("It was already there.") }
    default: throw AgentRefusal("There is no tool called \(tool.prefix(60)).") }
    return out
  }
  private func paint(_ n: Node, _ type: String, _ list: PaintList, _ a: JSON, _ isBox: Bool, _ make: (Edit) throws -> Void, _ out: inout Outcome) throws {
    guard type != "SECTION" else { throw AgentRefusal("Section colours can't be changed yet.") }
    func now() -> [Paint] { (list == .fills ? n.p.fills : n.p.strokes) ?? [] }
    let what = list == .fills ? "fill" : "stroke", action = a["action"] as? String ?? "set", color = try (a["color"] as? String).map(hex), opacity = (a["opacity"] as? NSNumber).map { CGFloat($0.doubleValue) }, visible = a["visible"] as? Bool, weight = (a["weight"] as? NSNumber).map { CGFloat($0.doubleValue) }
    if weight != nil, !isBox { throw AgentRefusal("The stroke width of \(AgentReads.type(type)) layers can't be changed yet.") }
    guard action != "set" || color != nil || opacity != nil || visible != nil || weight != nil else { throw AgentRefusal("Say what to change: color, opacity\(list == .strokes ? ", weight" : "") or visible.") }
    let paints = now(); var at = a["index"] as? Int ?? paints.firstIndex { $0.type == 0 }
    if a["index"] != nil, action != "add", !paints.indices.contains(at!) { throw AgentRefusal("There is no \(what) \(at!). This layer has \(paints.count).") }
    let linked = (list == .fills ? n.p.fillStyle : n.p.strokeStyle) != nil || at.map { paints.indices.contains($0) && paints[$0].colorVar != nil } ?? false
    if action == "remove" {
      guard let at = at ?? (paints.count == 1 ? 0 : nil) else { throw AgentRefusal(paints.isEmpty ? "This layer has no \(what)." : "Say which \(what) to remove, with index.") }
      try make(.paint(list, .remove(at)))
    } else if action == "add" || color != nil || opacity != nil || visible != nil {
      if action == "add" || at == nil {
        guard action == "add" || color != nil else { throw AgentRefusal(paints.isEmpty ? "This layer has no \(what) yet. Give a color to add one." : "This layer has no solid \(what). Say which one to change, with index.") }
        try make(.paint(list, .add)); at = now().count - 1 }
      guard let at else { return }
      if let color { guard now()[at].type == 0 else { throw AgentRefusal("That \(what) is a gradient or picture, so its colour can't be changed yet. Add a new one, or remove it first.") }; try make(.paint(list, .color(at, color))) }
      if let opacity { try make(.paint(list, .opacity(at, opacity))) }
      if let visible { try make(.paint(list, .visible(at, visible))) }
      if linked, action == "set" { out.notes.append("The \(what) was linked to a variable or style\(color != nil ? " and is now a plain colour" : "").") }
    }
    if let weight { try make(.strokeWeight(weight)) }
  }

  /// Takes the person to a layer. The only tool that moves their view.
  func reveal(_ a: Agent, _ g: Engine, _ id: String) throws -> JSON {
    let target = try change(g) { [self] () -> Result<(Int, String), Error> in Result { try g.sync {
      if home !== editor.canvas.page { others = [:]; home = editor.canvas.page }
      let (n, p) = try live(g, id, [:], view: true); return (p, n.p.name ?? "") } } }.get()
    if DispatchQueue.main.sync(execute: { editor.pageIndex != target.0 }) { DispatchQueue.main.sync { editor.changePage(target.0) } }
    let r = try change(g) { [self] () -> Result<CGRect?, Error> in Result {
      if home !== editor.canvas.page { others = [:]; home = editor.canvas.page }
      let (n, _) = try g.sync { try live(g, id, [:], view: true) }
      if n.p.type == "CANVAS" { editor.canvas.fit(Painter.bounds(n)); return nil }
      editor.canvas.selected = n; editor.reveal(n); editor.fill(n); editor.canvas.fit(n.pageFrame); return n.pageFrame } }.get()
    agents.show(a, "Showing you “\(target.1)”", page: target.0, r.map { [$0] } ?? [])
    return Wire.text(String(decoding: Wire.encode(["showing": id, "name": target.1]), as: UTF8.self))
  }
}
