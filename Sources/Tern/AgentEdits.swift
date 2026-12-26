import AppKit
import AgentKit
import FigCodec

/// Applies an agent's changes on the main thread, with the same document edits and the same undo history as a person's.
final class AgentEdits {
  static let readOnly = "\(appName) is set to Read only, so nothing was changed. Only the person can allow changes: in \(appName)'s menu bar, choose \(appName), Agent Access, then Read and write."
  unowned let agents: Agents
  var editor: Editor { agents.editor }
  /// Layers on pages the person isn't looking at. Dropped when they change page.
  private var others: [Int: Node] = [:]; private weak var home: Node?
  init(_ a: Agents) { agents = a }

  /// A layer that changed, for bringing the window up to date. `along` are layers that moved with it, such as the frames around a text that got longer.
  struct Touch { let node: Node, page: Int; var list = false, along: [Node] = [] }
  /// Within one call: which edit is being made, the pictures by edit, and styles made in it or looked up.
  var at = 0, photos: [Int: Photo] = [:], styles: [Int: SharedStyle] = [:], sets: [Int: JSON] = [:], known: [String: SharedStyle]?
  /// The file changed under the layers kept here, so they are read again when needed.
  func forget() { others = [:] }

  private static let verbs = ["reset_instance": "Reset", "detach_instance": "Detach", "set_property": "Property", "move_layer": "Move", "resize_layer": "Resize", "rotate_layer": "Rotate", "flip_layer": "Flip", "set_opacity": "Opacity", "set_visible": "Show or Hide", "rename_layer": "Rename", "set_text": "Text", "set_fill": "Fill", "set_stroke": "Stroke", "set_corner_radius": "Corner Radius", "create_layer": "Add Layer", "duplicate_layer": "Duplicate", "delete_layer": "Delete", "reorder_layer": "Reorder",
    "set_text_style": "Text", "set_gradient": "Gradient", "set_shadow": "Shadow", "set_image": "Image", "set_auto_layout": "Auto Layout", "set_layout_child": "Auto Layout", "make_component": "Create Component", "combine_variants": "Combine Variants", "create_instance": "Add Instance", "add_link": "Add Link", "remove_links": "Remove Links",
    "set_start": "Starting Point", "set_scroll": "Scrolling", "create_style": "Create Style", "apply_style": "Apply Style", "create_section": "Add Section", "set_page_color": "Page Colour", "create_variables": "Create Variables", "use_variable": "Use Variable",
    "set_locked": "Lock", "swap_fill_and_stroke": "Swap Fill and Stroke", "space_layers": "Spacing", "create_from_svg": "Add Drawing", "replace_variable_set": "Use Another Set"]
  /// Tools whose layer later edits of a batch can point at.
  private static let makers: Set<String> = ["create_layer", "duplicate_layer", "create_section", "create_instance", "make_component", "combine_variants", "detach_instance", "create_from_svg"]
  /// Adds or renames a page. The person stays where they are.
  private func pages(_ a: Agent, _ g: Engine, _ tool: String, _ args: JSON) -> Result<JSON, AgentRefusal> {
    editor.endTrial(); let s = g.scene, name = args["name"] as? String ?? ""; var made = -1
    do {
      let step = try g.sync { () -> Step in
        if tool == "add_page" { let r = try s.addPage(name, at: s.pages.count); made = r.1; return r.0 }
        guard let i = Scene.guid(args["id"] as? String ?? "").flatMap(s.position), s.pages.contains(i) else { throw AgentRefusal("There is no page \((args["id"] as? String ?? "").prefix(80)). list_pages has the ids. Nothing was changed.") }
        made = i; return try s.renamePage(i, name) }
      if !step.isEmpty { g.sync { s.loosen(step) }; alone { editor.remember(step, "\(tool == "add_page" ? "Add" : "Rename") Page by \(a.name)") }; editor.pagesChanged() }
      let title = g.sync { s.title(made) }; agents.show(a, (tool == "add_page" ? "Added" : "Renamed") + " a page: “\(title)”")
      return .success(["id": Scene.name(s.guid(of: made)), "name": title])
    } catch { return .failure((error as? AgentRefusal) ?? AgentRefusal(((error as? Refusal)?.message ?? "\(appName) couldn't make this change") + ". Nothing was changed.")) }
  }

  /// Waits for a moment when the person isn't dragging and the drawing thread has let go, then runs `f` on the main thread.
  func change<T>(_ g: Engine, _ f: @escaping () -> T) throws -> T {
    let end = Date().addingTimeInterval(10)
    while true {
      let (same, ready) = DispatchQueue.main.sync { (editor.engine === g, editor.complete && editor.texting == nil && !(NSApp.isActive && NSEvent.pressedMouseButtons != 0)) }
      guard same else { throw AgentRefusal("The person closed that file or switched to another. Nothing was changed.") }
      if ready { break }
      if Date() > end { throw AgentRefusal("\(appName) is still loading this page, or the person is dragging or typing. Nothing was changed. Try again in a moment.") }
      usleep(30_000)
    }
    // Without this the main thread could wait for a tile to finish drawing, which people feel as a stutter.
    let quiet = DispatchSemaphore(value: 0), done = DispatchSemaphore(value: 0)
    g.run(urgent: true) { g.access.unlock(); quiet.signal(); _ = done.wait(timeout: .now() + 2); g.access.lock() }
    _ = quiet.wait(timeout: .now() + 3); defer { done.signal() }
    return DispatchQueue.main.sync(execute: f)
  }

  func run(_ a: Agent, _ g: Engine, _ tool: String, _ args: JSON) throws -> JSON {
    if tool == "replace_variable_set" { return try exchange(a, g, args) }
    let list: [(String, JSON)] = tool == "batch" ? (args["edits"] as? [JSON] ?? []).map { ($0["tool"] as? String ?? "", $0["arguments"] as? JSON ?? [:]) } : [(tool, args)], many = tool == "batch"
    if many { for (i, e) in list.enumerated() { guard let t = Tool.named[e.0], Tool.batchable.contains(e.0) else { throw AgentRefusal("Edit \(i) uses \(e.0.prefix(60)), which can't go in a batch. Nothing was changed.") }
      if e.1["file"] != nil { throw AgentRefusal("Edit \(i): pass file once, next to edits. Nothing was changed.") }
      if let p = problem(e.1, t.schema) { throw AgentRefusal("Edit \(i) (\(e.0)): \(p). Nothing was changed.") } } }
    let pics = try pictures(list, many: many)
    let r: Result<JSON, AgentRefusal> = try change(g) { [self] in
      guard editor.engine === g else { return .failure(AgentRefusal("The person closed that file or switched to another. Nothing was changed.")) }
      guard Access.current == .write else { return .failure(AgentRefusal(Access.current == .off ? Access.refusal : Self.readOnly)) }     // it may have changed while waiting
      photos = pics; styles = [:]; sets = [:]; known = nil; defer { photos = [:]; styles = [:]; sets = [:]; known = nil }
      return tool == "add_page" || tool == "rename_page" ? pages(a, g, tool, args) : apply(a, g, list, many: many) }
    return Wire.text(String(decoding: Wire.encode(try r.get()), as: UTF8.self))
  }

  struct Outcome { var node: Node?, page: Int, steps: [Touch], notes: [String] = [], gone = false, more: JSON = [:] }

  private func apply(_ a: Agent, _ g: Engine, _ list: [(String, JSON)], many: Bool) -> Result<JSON, AgentRefusal> {
    editor.endTrial()
    if home !== editor.canvas.page { others = [:]; home = editor.canvas.page }
    var steps: [Touch] = [], results: [JSON] = [], ids: [Any] = [], made: [Int: (Node, Int)] = [:], dirty = CGRect.null, touched: [(Node, Int)] = [], taken: Step?
    let failed = g.sync { () -> AgentRefusal? in
      // Everything together is one step. If a part of it fails, all of it goes back.
      do { taken = try g.scene.recorded(g.archive) { for (i, e) in list.enumerated() {
          at = i
        do {
          let o = try one(g, e.0, e.1, made, &steps, &dirty)
          if let n = o.node { if Self.makers.contains(e.0) { made[i] = (n, o.page) }; if !o.gone { touched.append((n, o.page)) } }
          var r: JSON = [:]
          if let n = o.node { r["id"] = g.scene.id(n); if o.gone { r["deleted"] = true } else { let t = n.p.transform ?? .identity, s = n.p.size ?? .zero; r["name"] = n.p.name ?? ""; r["x"] = tidy(t.tx); r["y"] = tidy(t.ty); r["width"] = tidy(s.width); r["height"] = tidy(s.height) } }
          r.merge(o.more) { $1 }; if e.0 == "create_variables" { sets[i] = o.more }; if !o.notes.isEmpty { r["note"] = o.notes.joined(separator: " ") }
          results.append(r); ids.append(Self.makers.contains(e.0) || e.0 == "create_style" || e.0 == "create_variables" ? r["id"] ?? NSNull() : NSNull())
        } catch {
          let why = (error as? AgentRefusal)?.text ?? (error as? Refusal).map { $0.message + "." } ?? "\(appName) couldn't make this change (\(error))."
          throw AgentRefusal(many ? "Edit \(i) (\(e.0)) failed: \(why) Nothing was changed, including the edits before it." : why + " Nothing was changed.") }
      } } } catch { return error as? AgentRefusal ?? AgentRefusal("\(appName) couldn't make this change. Nothing was changed.") }
      if !dirty.isNull { dirty = g.painter.affected(dirty) }; return nil }
    if let failed { settle(steps, dirty); return .failure(failed) }
    if let taken, !taken.isEmpty {
      if steps.contains(where: { $0.page != editor.pageIndex }) { g.scene.loosen(taken) }
      let what = many ? (list.count == 1 ? "1 Change" : "\(list.count) Changes") : Self.verbs[list[0].0] ?? "Change"
      alone { editor.remember(taken, "\(what) by \(a.name)") }; settle(steps, dirty); if g.sync({ g.scene.modes.about(taken) }) { editor.modes.followed(taken) } }
    let here = touched.last?.1 ?? editor.pageIndex, boxes = g.sync { touched.filter { $0.1 == here && !g.scene.isGone($0.0.index) }.map { $0.0.pageFrame } }
    let name = touched.last?.0.p.name ?? ""
    agents.show(a, many ? "Made \(list.count) changes" : (Self.verbs[list[0].0] ?? "Change") + (name.isEmpty ? "" : ": “\(name)”"), page: here, boxes)
    return .success(many ? ["edits": results, "new_ids": ids, "undo": "one step"] : results.first ?? [:])
  }

  /// Keeps an agent's change out of any undo step the person has open.
  func alone(_ f: () -> Void) {
    let u = editor.undo; guard !u.isUndoing, !u.isRedoing else { f(); return }
    while u.groupingLevel > 0 { u.endUndoGrouping() }
    u.groupsByEvent = false; u.beginUndoGrouping(); f(); u.endUndoGrouping(); u.groupsByEvent = true
  }
  /// The place a layer takes up has to be painted again. `apply` adds what glass over it blurs, once for all changes.
  func mark(_ n: Node?, _ page: Int, _ r: inout CGRect) { if let n, page == editor.pageIndex, n.p.type != "CANVAS" { r = r.union(n.reach) } }

  /// Where a step left something behind has to be painted again as well.
  func left(_ s: Step, _ page: Int, _ r: inout CGRect) { if page == editor.pageIndex, let p = editor.canvas.page, let g = editor.engine { for q in g.scene.left(by: s, on: p) { r = r.union(q) } } }

  // Bringing the window up to date without moving anything the person is using
  private var rows: [Node] = [], structure = false, waiting = false, stale = false
  private func settle(_ steps: [Touch], _ dirty: CGRect) {
    let e = editor; e.unsaved = e.exported || (e.engine?.scene.doc.hasChanges ?? false); e.titled()
    let mine = steps.filter { $0.page == e.pageIndex }
    if let g = e.engine, e.canvas.selection.contains(where: { g.scene.isGone($0.index) }) { e.canvas.select(e.canvas.selection.filter { !g.scene.isGone($0.index) }); e.fill(e.canvas.selected) }
    let more = e.fresher(); if !dirty.isNull || !more.isEmpty { e.canvas.invalidate((dirty.isNull ? [] : [dirty]) + more) }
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
  func live(_ g: Engine, _ id: String, _ made: [Int: (Node, Int)], view: Bool = false, inside: Bool = false) throws -> (Node, Int) {
    let r = try found(g, id, made, view: view, inside: inside)
    // A variant that only shows because a variable leads to it is written first, as when somebody changes something in it by hand.
    if !view { let t = g.scene.turned(around: [r.0]); if !t.isEmpty { _ = try g.scene.settle(t) } }; return r }
  private func found(_ g: Engine, _ id: String, _ made: [Int: (Node, Int)], view: Bool, inside: Bool) throws -> (Node, Int) {
    if id.hasPrefix("$") {
      // $3 is the layer edit 3 made, $3/Label the layer called Label inside it.
      let cut = id.firstIndex(of: "/") ?? id.endIndex; guard let k = Int(id[id.index(after: id.startIndex)..<cut]), let n = made[k] else { throw AgentRefusal("\(id.prefix(20)) does not point to a layer made earlier in this batch.") }; guard cut < id.endIndex else { return n }
      let name = String(id[id.index(after: cut)...]); var q = n.0.children, i = 0; while i < q.count, i < 20_000, q[i].p.name != name { q += q[i].children; i += 1 }
      guard i < q.count, q[i].p.name == name else { throw AgentRefusal("\(id[..<cut]) has no layer called \(name.prefix(60)) in it.") }
      if q[i].insideInstance, !view, !inside { throw AgentRefusal("“\(name.prefix(60))” is inside a component instance, so this can only be done in the main component.") }; return (q[i], n.1) }
    var steps = id.hasPrefix("I") ? id.dropFirst().split(separator: ";", omittingEmptySubsequences: false).map(String.init) : [id]
    // I$5;$2 : the layer edit 2 made in the component, inside the instance edit 5 made.
    for (i, t) in steps.enumerated() where t.hasPrefix("$") { guard let k = Int(t.dropFirst()), let n = made[k] else { throw AgentRefusal("\(t.prefix(20)) does not point to a layer made earlier in this batch.") }; steps[i] = Scene.name(g.scene.guid(of: n.0.index)) }
    if steps.count > 1, !view, !inside { throw AgentRefusal("Layer \(id.prefix(80)) is inside a component instance, so it can't be moved, resized, renamed, copied, reordered or deleted there. Change the main component, or the instance itself.") }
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
  /// Tools that also work on layers inside an instance.
  static let insides: Set<String> = ["set_text_style", "set_gradient", "set_shadow", "set_image", "add_link", "remove_links", "apply_style", "use_variable", "set_text", "set_fill", "set_stroke", "set_opacity", "set_visible", "set_corner_radius", "set_property", "reset_instance"]
  func hex(_ s: String) throws -> [CGFloat] {
    guard let c = ColorField.parse(s)?.usingColorSpace(.sRGB) else { throw AgentRefusal("\"\(s.prefix(30))\" is not a hex colour such as #1A73E8.") }; return [c.redComponent, c.greenComponent, c.blueComponent] }

  /// Makes one change. Steps are added as they happen, so a failure part way can be taken back.
  func one(_ g: Engine, _ tool: String, _ a: JSON, _ made: [Int: (Node, Int)], _ steps: inout [Touch], _ dirty: inout CGRect) throws -> Outcome {
    let s = g.scene
    func num(_ k: String) -> CGFloat? { (a[k] as? NSNumber).map { CGFloat($0.doubleValue) } }
    if let o = try handling(g, tool, a, made, &steps, &dirty) { return o }
    if let o = try making(g, tool, a, made, &steps, &dirty) { return o }
    let (n, page) = try live(g, a["id"] as? String ?? "", made, inside: Self.insides.contains(tool)), t = n.p.transform ?? .identity, size = n.p.size ?? .zero, type = n.p.type ?? ""
    guard type != "CANVAS" else { throw AgentRefusal("That is a page, not a layer. A page can only be renamed, with rename_page.") }
    guard !s.isGone(n.index) else { throw AgentRefusal("That layer has been deleted.") }
    var out = Outcome(node: n, page: page, steps: [])
    let isBox = Painter.boxes.contains(type), stacked = (n.parent?.p.stack ?? 0) > 0
    mark(n, page, &dirty); defer { mark(n, page, &dirty) }
    func make(_ e: Edit) throws { if let why = s.closed(n, text: false) { throw AgentRefusal(why + ".") }; try s.edit(n, e); steps.append(Touch(node: n, page: page)) }
    /// For changes that others may have to make room for.
    func reflow(_ f: () throws -> Step) throws {
      do { let r = try f(), q = r.changed + r.parents.map(\.node); steps.append(Touch(node: n, page: page, list: !r.parents.isEmpty, along: q)); for k in q { mark(k, page, &dirty) }; left(r, page, &dirty); if q.count > 1 { mark(n.parent ?? n, page, &dirty) } } catch let r as Refusal { throw AgentRefusal(r.message + ".") } }
    switch tool {
    case "move_layer":
      guard num("x") != nil || num("y") != nil else { throw AgentRefusal("Give x, y or both.") }
      if s.seated(n) { throw AgentRefusal("Its parent uses auto layout, which decides where it goes. Use reorder_layer to change its place.") }
      try reflow { try s.change([(n, [.move(CGPoint(x: num("x") ?? t.tx, y: num("y") ?? t.ty))])]) }
    case "resize_layer":
      guard num("width") != nil || num("height") != nil else { throw AgentRefusal("Give width, height or both.") }
      guard editor.canvas.canResize(n) else { throw AgentRefusal(s.hindrance(n).map { $0.message + "." } ?? (n.p.stack == 3 ? "This grid has settings that can't be changed here yet, so it can't be resized." : "\(AgentReads.type(type)) layers can't be resized.")) }
      try reflow { try s.change([(n, [.resize(CGSize(width: num("width") ?? size.width, height: num("height") ?? size.height))])]) }
    case "rotate_layer": try make(.transform(editor.turned(t, size, (num("degrees") ?? 0) - CGFloat(angle(t)))))
    case "flip_layer": let h = a["direction"] as? String == "horizontal"; try make(.transform(CGAffineTransform(a: h ? -1 : 1, b: 0, c: 0, d: h ? 1 : -1, tx: h ? size.width : 0, ty: h ? 0 : size.height).concatenating(t)))
    case "set_text":
      guard type == "TEXT" else { throw AgentRefusal("\(AgentReads.type(type)) layers have no text to change.") }
      if let why = s.closed(n) { throw AgentRefusal(why + ".") }
      var m = try s.textModel(n); if let why = m.untouchable { throw AgentRefusal(why + ".") }
      if !m.missingFonts.isEmpty { throw AgentRefusal("This text uses \(m.missingFonts.joined(separator: ", ")), which isn't installed on this Mac. Ask the person to install it, or to choose another font in \(appName).") }
      // Letters that stay keep their own styles; new ones take the style they are next to.
      let new = Array((a["text"] as? String ?? "").replacingOccurrences(of: "\r\n", with: "\n").unicodeScalars), old = m.chars, head = zip(old, new).prefix { $0 == $1 }.count
      let tail = zip(old.dropFirst(head).reversed(), new.dropFirst(head).reversed()).prefix { $0 == $1 }.count, r = head..<(old.count - tail)
      guard !new.isEmpty else { throw AgentRefusal("Give some text. To remove the layer, use delete_layer.") }
      if r.isEmpty, new.count == old.count { out.notes.append("It already says that."); break }
      var part = String.UnicodeScalarView(); part.append(contentsOf: new[head..<(new.count - tail)])
      m.replace(r, with: String(part), style: m.ids.isEmpty ? 0 : m.ids[min(!r.isEmpty ? r.lowerBound : max(0, r.lowerBound - 1), m.ids.count - 1)])
      try reflow { try s.changeText(n) { try $0.write(n, m) } }
      if !stacked || n.insideInstance { out.notes.append("Only frames with auto layout grow with their text, so check a screenshot if the text got longer.") }
    case "set_opacity": try make(.opacity(num("opacity") ?? 1))
    case "set_visible": try reflow { try s.change([(n, [.visible(a["visible"] as? Bool ?? true)])]) }
    case "rename_layer":
      if let p = n.parent, n.p.type == "SYMBOL", s.isVariantSet(p) { _ = try s.renameVariant(n, a["name"] as? String ?? ""); steps.append(Touch(node: n, page: page, list: true)); break }
      try make(.rename((a["name"] as? String ?? "").replacingOccurrences(of: "\0", with: "")))
    case "set_corner_radius":
      guard isBox, !["SECTION", "ELLIPSE"].contains(type) else { throw AgentRefusal("\(AgentReads.type(type)) layers don't have corners to round.") }
      try make(.radius(num("radius") ?? 0))
    case "set_fill", "set_stroke": try paint(n, type, tool == "set_fill" ? .fills : .strokes, a, isBox, make, &out)
    case "duplicate_layer":
      if s.holdsMain(n.index) || !n.insideInstance && type != "CANVAS" && !s.canCopy(n) {
        let (st, new) = try s.duplicate([n], by: CGPoint(x: num("dx") ?? 0, y: num("dy") ?? 0)); _ = st; steps.append(Touch(node: n, page: page, list: true)); guard let c = new.first else { break }
        mark(c, page, &dirty); out.node = c; if s.holdsMain(n.index) { out.notes.append("Copying a main component gives an instance of it.") }; break }
      guard s.canCopy(n) else { throw AgentRefusal("This layer can't be copied here.") }
      if stacked { var c: [Node] = []; try reflow { let r = try s.duplicate([n], by: .zero); c = r.1; return r.0 }; out.node = c.first; break }
      let c = try s.duplicate(n, offset: CGPoint(x: num("dx") ?? 0, y: num("dy") ?? 0)); steps.append(Touch(node: c, page: page, list: true)); mark(c, page, &dirty); out.node = c
    case "delete_layer":
      if s.holdsMain(n.index) { _ = try s.delete([n]); steps.append(Touch(node: n, page: page, list: true)); out.gone = true; out.notes.append("Its instances keep working. The component is kept out of sight in the file."); break }
      if stacked { try reflow { try s.delete([n]) } } else { _ = try s.remove(n); steps.append(Touch(node: n, page: page, list: true)) }; out.gone = true
    case "set_property":
      let name = a["name"] as? String ?? "", all = s.properties(n); guard type == "INSTANCE" else { throw AgentRefusal("Only component instances have properties.") }
      guard let p = all.first(where: { $0.name == name }) else { throw AgentRefusal("This instance has no property called \(name.prefix(60)). It has: \(all.filter { $0.kind == .text || $0.kind == .bool }.map(\.name).joined(separator: ", ")).") }
      let v: Scene.Value; switch p.kind { case .text: guard let t = a["text"] as? String, !t.isEmpty else { throw AgentRefusal("\(name) is a text property. Give text.") }; v = .text(t.replacingOccurrences(of: "\r\n", with: "\n"))
        case .bool: guard let b = a["on"] as? Bool else { throw AgentRefusal("\(name) is an on/off property. Give on.") }; v = .bool(b)
        default: throw AgentRefusal("\(name) chooses a component. That can't be changed yet.") }
      if p.value == v { out.notes.append("It is already set to that."); break }
      _ = try s.setProperty(n, p.id, v); steps.append(Touch(node: n, page: page, list: type == "INSTANCE")); out.notes.append("Sizes around it stay as they are, so check a screenshot.")
    case "reset_instance":
      let what = a["what"] as? String, d = s.differences(n).filter { what == nil || $0.what == what! }; guard !d.isEmpty else { out.notes.append("Nothing here differs from the component."); break }
      _ = try s.reset(n, d); steps.append(Touch(node: n, page: page, list: type == "INSTANCE")); out.notes.append("\(d.count) change\(d.count == 1 ? "" : "s") taken back.")
    case "detach_instance":
      let (st, new) = try s.detach([n]); _ = st; steps.append(Touch(node: n, page: page, list: true)); if let c = new.first { out.node = c; mark(c, page, &dirty) }
    case "reorder_layer":
      let to = a["to"] as? String ?? ""
      if stacked { let was = n.parent?.children.firstIndex { $0 === n }; try reflow { try s.reorder([n], up: to == "front" || to == "forward", all: to == "front" || to == "back") }
        out.notes.append(n.parent?.children.firstIndex { $0 === n } == was ? "It was already there." : "Its parent uses auto layout, so this also moved it."); break }
      if try s.reorder(n, up: to == "front" || to == "forward", all: to == "front" || to == "back") != nil { steps.append(Touch(node: n, page: page, list: true)) } else { out.notes.append("It was already there.") }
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
      editor.canvas.selected = n; editor.follow(n); editor.canvas.fit(n.pageFrame); return n.pageFrame } }.get()
    agents.show(a, "Showing you “\(target.1)”", page: target.0, r.map { [$0] } ?? [])
    return Wire.text(String(decoding: Wire.encode(["showing": id, "name": target.1]), as: UTF8.self))
  }
}
