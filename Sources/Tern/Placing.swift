import AppKit
import FigCodec
import UniformTypeIdentifiers

/// Pictures from outside: files, dropped or pasted. They are read and made ready away from the main thread.
enum Outside {
  case file(URL), data(Data)
  static func isPicture(_ u: URL) -> Bool { UTType(filenameExtension: u.pathExtension).map { t in Photo.kinds.contains { t.conforms(to: $0) } } ?? false }
  /// What a pasteboard holds. Files come first: with a file there is often a picture of its icon as well.
  static func on(_ b: NSPasteboard) -> [Outside] {
    let files = (b.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []; if !files.isEmpty { return files.filter(isPicture).map { .file($0) } }
    for k in [UTType.png, .jpeg, .heic, .webP, .gif, .tiff] { if let d = b.data(forType: .init(k.identifier)) { return [.data(d)] } }; return [] }
  static func has(_ b: NSPasteboard) -> Bool { b.availableType(from: [UTType.png, .jpeg, .heic, .webP, .gif, .tiff].map { .init($0.identifier) }) != nil || b.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true, .urlReadingContentsConformToTypes: Photo.kinds.map(\.identifier)]) }
  func picture() throws -> Photo { switch self { case .data(let d): return try Photo(d, name: "Image"); case .file(let u): return try Photo(contentsOf: u) } }
}

extension Editor {
  var canPaste: Bool { StyleClip.ready != nil || LinkClip.ready != nil || Clip.waits || RowClip.ready != nil || Outside.hasLayers(Share.board) || hasWords }
  /// Makes pictures ready and hands them over, unless another design was opened meanwhile. Those that can't be read are named once.
  func read(_ l: [Outside], _ then: @escaping ([Photo]) -> Void) {
    guard !l.isEmpty, let g = engine else { return }; let page = canvas.page
    DispatchQueue.global(qos: .userInitiated).async { var out: [Photo] = [], wrong: Refusal?
      for o in l { autoreleasepool { do { out.append(try o.picture()) } catch { wrong = error as? Refusal ?? Refusal("That picture can't be opened") } } }
      DispatchQueue.main.async { guard self.engine === g, self.canvas.page === page else { return }; if !out.isEmpty { then(out) }; if let wrong { self.say(wrong) } else if out.contains(where: \.stopped), let r = self.root { Toast.show("GIFs are placed as still images for now", .info, in: r) } } } }
  func fill(_ l: [Node], _ list: PaintList, _ i: Int?, from o: Outside) { read([o]) { [weak self] ready in self?.act { g in (try g.scene.fill(l, with: ready[0], list, at: i, g.archive), l) } } }

  private func ask(many: Bool) -> [URL] { let p = NSOpenPanel(); p.allowedContentTypes = Photo.kinds + (many ? [.svg] : []); p.allowsMultipleSelection = many; return p.ask() == .OK ? p.urls : [] }
  /// Another picture for one of the paints.
  func choosePicture(_ n: Node, _ list: PaintList, _ i: Int) { if let u = ask(many: false).first { let l = picked.contains { $0 === n } ? picked : [n]; work.open = (list, i); fill(l, list, i, from: .file(u)) } }
  /// A picture for the fill the Paint tool has in hand.
  func choosePicture(for w: any LoosePaint) { if let u = ask(many: false).first { take(.file(u), for: w) } }
  func take(_ o: Outside, for w: any LoosePaint) { read([o]) { [weak w] l in w?.change(picture: .use(l[0])); PaintWindow.current?.picker.back() } }
  /// Layers become pictures, twice as fine as the design, in the same places.
  func rasterize() { if multi.stops() { return };
    guard let g = engine, let root, !picked.isEmpty else { NSSound.beep(); return }; let l = g.sync { g.scene.tops(picked) }, page = canvas.page; if l.contains(where: \.insideInstance) { Toast.show("Layers in an instance can't be rasterized", .info, in: root); return }
    DispatchQueue.global(qos: .userInitiated).async { let p = Painter(g.scene, g.archive); let r = Result { try l.map { n in let x = try g.shared { _ in try p.raster(n, scale: 2) }; return (node: n, photo: x.photo, frame: x.frame) } }
      DispatchQueue.main.async { guard self.engine === g, self.canvas.page === page else { return }; switch r { case .success(let all): self.act { g in try g.scene.rasterize(all, g.archive) as (Step, [Node]?) }; case .failure(let e): self.say(e as? Refusal ?? Refusal("That couldn't be drawn")) } } } }
  @objc func placeImages() { if looksOnly() { return }; PicturePlacer.start(self, ask(many: true).map { .file($0) }) }
  /// In the middle of the selected frame, or of what is in view.
  func placeInView(_ l: [Outside]) {
    guard canvas.page != nil else { return }
    if let p = placeChosen() { place(l, at: p.at, in: p.home, follows: true); return }
    let v = canvas.visiblePage, c = CGPoint(x: v.midX, y: v.midY); if let n = canvas.taker(c) { place(l, at: c, in: n, follows: true) } }
  /// Pictures copied elsewhere. False when there are none.
  /// One picture on selected shapes takes the place of their fills. "Select specific fill layer to paste and replace with images or videos without overriding all fills" (Figma, 28 March 2023), and
  /// "copying as PNGs and pasting them in the image placeholders": https://help.figma.com/hc/en-us/articles/31010075634967
  func pastePictures() -> Bool {
    let l = Outside.layers(on: Share.board); if l.isEmpty { return false }; let on = picked
    guard l.count == 1, !l[0].isDrawing, !on.isEmpty, on.allSatisfy({ Canvas.shapes.contains($0.p.type ?? "") }), let g = engine else { placeInView(l); return true }; let page = canvas.page
    DispatchQueue.global(qos: .userInitiated).async { let made = Result { try l[0].picture() }
      DispatchQueue.main.async { guard self.engine === g, self.canvas.page === page else { return }
        switch made { case .failure(let e): self.say(e as? Refusal ?? Refusal("That picture can't be opened")); case .success(let p): self.act { g in (try g.scene.fill(on, only: p, g.archive), on) } } } }
    return true }
  /// The same with its top left corner on that of what is selected, in front of it or in its place: https://help.figma.com/hc/en-us/articles/4409078832791
  func pastePictures(over instead: Bool) -> Bool {
    let all = Outside.layers(on: Share.board), l = picked; guard !all.isEmpty, !l.isEmpty, let g = engine else { return false }; let page = canvas.page
    DispatchQueue.global(qos: .userInitiated).async { let made = Result { try all.map { try $0.arrival() } }
      DispatchQueue.main.async { guard self.engine === g, self.canvas.page === page else { return }
        switch made { case .failure(let e): self.say(e as? Refusal ?? Refusal("That picture can't be opened"))
          case .success(let new): self.act { g in
            /// Made where they would lie around a point, then moved so that their corner is where it belongs.
            func put(_ p: Node, _ above: Node, _ corner: CGPoint) throws -> [Node] {
              if let o = g.scene.obstacle(into: p) { throw o }; let r = try g.scene.place(new, at: corner, in: p, g.archive).1; let b = r.reduce(CGRect.null) { $0.union($1.pageFrame) }
              if !p.arranges { _ = try g.scene.settle(r, from: r.map(\.pageFrame), to: r.map { $0.pageFrame.offsetBy(dx: corner.x - b.minX, dy: corner.y - b.minY) }) }; if let i = p.children.firstIndex(where: { $0 === above }) { _ = try g.scene.move(r, into: p, at: i + 1) }; return r }
            if instead { return try g.scene.replace(l, box: .zero) { p, n, d in try put(p, n, d) } as (Step, [Node]?) }
            var out: [Node] = []; let s = try g.scene.recorded { let t = g.scene.tops(l); guard let n = t.last, let p = n.parent else { throw Refusal("Select a layer first") }; out = try put(p, n, t.reduce(CGRect.null) { $0.union($1.pageFrame) }.origin) }; return (s, out) } } } }
    return true }
}

/// Files dropped on the canvas. One picture let go over a shape fills it; anywhere else, or with Option held, pictures become layers of their own. An SVG always does.
extension Canvas {
  private var editor: Editor? { pane }
  static let shapes: Set<String> = ["ROUNDED_RECTANGLE", "RECTANGLE", "ELLIPSE", "VECTOR", "STAR", "REGULAR_POLYGON", "BOOLEAN_OPERATION"]
  func takeFiles() { registerForDraggedTypes(Outside.dragged) }
  private func page(_ s: NSDraggingInfo) -> CGPoint { let p = convert(s.draggingLocation, from: nil); return CGPoint(x: origin.x + p.x / zoom, y: origin.y + p.y / zoom) }
  /// The shape that would be filled.
  func shape(under p: CGPoint, _ count: Int) -> Node? { guard count == 1, let n = hit(p, deep: true), Self.shapes.contains(n.p.type ?? "") else { return nil }; return n }
  private func aim(_ s: NSDraggingInfo) -> NSDragOperation {
    guard let e = editor, e.ready, only == nil, e.browser.player == nil else { return [] }; let b = s.draggingPasteboard, files = (b.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
    if files.contains(where: Drafts.isDesign) { hover(nil); return .copy }
    if e.onlyLooks { return [] }
    guard files.isEmpty ? Outside.hasLayers(b) : files.contains(where: { Outside.isPicture($0) || Outside.isDrawing($0) }) else { return [] }
    let p = page(s), n = NSEvent.modifierFlags.contains(.option) || files.first.map(Outside.isDrawing) ?? !Outside.has(b) ? nil : shape(under: p, max(files.count, 1)); hover(n ?? container(p).flatMap { $0 === self.page ? nil : $0 }); return .copy }
  override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { aim(s) }
  override func draggingUpdated(_ s: NSDraggingInfo) -> NSDragOperation { aim(s) }
  override func draggingExited(_ s: NSDraggingInfo?) { hover(nil) }
  override func performDragOperation(_ s: NSDraggingInfo) -> Bool {
    hover(nil); guard let e = editor else { return false }; let b = s.draggingPasteboard
    let l = s.designs; if !l.isEmpty { l.forEach(e.open); return true }
    return take(Outside.layers(on: b), at: page(s), apart: NSEvent.modifierFlags.contains(.option)) }
  func take(_ l: [Outside], at p: CGPoint, apart: Bool) -> Bool {
    guard !l.isEmpty, let e = editor, !e.onlyLooks else { return false }; Desk.enter(e); window?.makeFirstResponder(self)
    if !apart, !l[0].isDrawing, let n = shape(under: p, l.count) { let i = (n.p.fills ?? []).lastIndex { $0.type == 5 && $0.visible } ?? (n.p.fills ?? []).lastIndex { $0.visible }; e.fill([n], .fills, i, from: l[0]) } else if let home = taker(p) { e.place(l, at: p, in: home) }; return true }
}
