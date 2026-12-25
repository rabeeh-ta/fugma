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
  var canPaste: Bool { Clip.ready != nil || RowClip.ready != nil || Outside.has(Share.board) || hasWords }
  /// Makes pictures ready and hands them over, unless another design was opened meanwhile. Those that can't be read are named once.
  func read(_ l: [Outside], _ then: @escaping ([Photo]) -> Void) {
    guard !l.isEmpty, let g = engine else { return }; let page = canvas.page
    DispatchQueue.global(qos: .userInitiated).async { var out: [Photo] = [], wrong: Refusal?
      for o in l { autoreleasepool { do { out.append(try o.picture()) } catch { wrong = error as? Refusal ?? Refusal("That picture can't be opened") } } }
      DispatchQueue.main.async { guard self.engine === g, self.canvas.page === page else { return }; if !out.isEmpty { then(out) }; if let wrong { self.say(wrong) } } } }
  /// Places pictures in a frame, the first with its middle at a point of the page.
  func place(_ l: [Outside], at p: CGPoint, in parent: Node) { read(l) { [weak self] ready in self?.land(in: parent, at: p) { g in let r = try g.scene.place(ready, at: p, in: parent, g.archive); return (r.0, r.1) } } }
  func fill(_ l: [Node], _ list: PaintList, _ i: Int?, from o: Outside) { read([o]) { [weak self] ready in self?.act { g in (try g.scene.fill(l, with: ready[0], list, at: i, g.archive), l) } } }

  private func ask(many: Bool) -> [URL] { let p = NSOpenPanel(); p.allowedContentTypes = Photo.kinds; p.allowsMultipleSelection = many; return p.ask() == .OK ? p.urls : [] }
  /// Another picture for one of the paints.
  func choosePicture(_ n: Node, _ list: PaintList, _ i: Int) { if let u = ask(many: false).first { let l = picked.contains { $0 === n } ? picked : [n]; work.open = (list, i); fill(l, list, i, from: .file(u)) } }
  /// Layers become pictures, twice as fine as the design, in the same places.
  func rasterize() {
    guard let g = engine, let root, !picked.isEmpty else { NSSound.beep(); return }; let l = g.sync { g.scene.tops(picked) }, page = canvas.page; if l.contains(where: \.insideInstance) { Toast.show("Layers in an instance can't be rasterized", .info, in: root); return }
    DispatchQueue.global(qos: .userInitiated).async { let p = Painter(g.scene, g.archive); let r = Result { try l.map { n in let x = try g.shared { _ in try p.raster(n, scale: 2) }; return (node: n, photo: x.photo, frame: x.frame) } }
      DispatchQueue.main.async { guard self.engine === g, self.canvas.page === page else { return }; switch r { case .success(let all): self.act { g in try g.scene.rasterize(all, g.archive) as (Step, [Node]?) }; case .failure(let e): self.say(e as? Refusal ?? Refusal("That couldn't be drawn")) } } } }
  @objc func placeImages() { let l = ask(many: true); if !l.isEmpty { placeInView(l.map { .file($0) }) } }
  /// In the middle of the selected frame, or of what is in view.
  func placeInView(_ l: [Outside]) {
    guard canvas.page != nil, let g = engine else { return }
    if picked.count == 1, let n = picked.first, ["FRAME", "SYMBOL"].contains(n.p.type ?? ""), !n.isGroup, g.sync({ g.scene.obstacle(into: n) }) == nil { let f = n.pageFrame; place(l, at: CGPoint(x: f.midX, y: f.midY), in: n); return }
    let v = canvas.visiblePage, c = CGPoint(x: v.midX, y: v.midY); if let n = canvas.taker(c) { place(l, at: c, in: n) } }
  /// Pictures copied elsewhere. False when there are none.
  func pastePictures() -> Bool { let l = Outside.on(Share.board); if l.isEmpty { return false }; placeInView(l); return true }
}

/// Files dropped on the canvas. One picture let go over a shape fills it; anywhere else, or with Option held, pictures become layers of their own.
extension Canvas {
  private var editor: Editor? { window?.delegate as? Editor }
  private static let shapes: Set<String> = ["ROUNDED_RECTANGLE", "RECTANGLE", "ELLIPSE", "VECTOR", "STAR", "REGULAR_POLYGON", "BOOLEAN_OPERATION"]
  func takeFiles() { registerForDraggedTypes([.fileURL, .png, .tiff]) }
  private func page(_ s: NSDraggingInfo) -> CGPoint { let p = convert(s.draggingLocation, from: nil); return CGPoint(x: origin.x + p.x / zoom, y: origin.y + p.y / zoom) }
  /// The shape that would be filled.
  func shape(under p: CGPoint, _ count: Int) -> Node? { guard count == 1, let n = hit(p, deep: true), Self.shapes.contains(n.p.type ?? "") else { return nil }; return n }
  private func aim(_ s: NSDraggingInfo) -> NSDragOperation {
    guard let e = editor, e.ready, only == nil, e.browser.player == nil else { return [] }; let b = s.draggingPasteboard, files = (b.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
    if files.contains(where: { $0.pathExtension.lowercased() == "fig" }) { hover(nil); return .copy }
    guard files.isEmpty ? Outside.has(b) : files.contains(where: Outside.isPicture) else { return [] }
    let p = page(s), n = NSEvent.modifierFlags.contains(.option) ? nil : shape(under: p, max(files.count, 1)); hover(n ?? container(p).flatMap { $0 === self.page ? nil : $0 }); return .copy }
  override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { aim(s) }
  override func draggingUpdated(_ s: NSDraggingInfo) -> NSDragOperation { aim(s) }
  override func draggingExited(_ s: NSDraggingInfo?) { hover(nil) }
  override func performDragOperation(_ s: NSDraggingInfo) -> Bool {
    hover(nil); guard let e = editor else { return false }; let b = s.draggingPasteboard
    let l = s.designs; if !l.isEmpty { l.forEach(e.open); return true }
    return take(Outside.on(b), at: page(s), apart: NSEvent.modifierFlags.contains(.option)) }
  func take(_ l: [Outside], at p: CGPoint, apart: Bool) -> Bool {
    guard !l.isEmpty, let e = editor else { return false }; window?.makeFirstResponder(self)
    if !apart, let n = shape(under: p, l.count) { let i = (n.p.fills ?? []).lastIndex { $0.type == 5 && $0.visible } ?? (n.p.fills ?? []).lastIndex { $0.visible }; e.fill([n], .fills, i, from: l[0]) } else if let home = taker(p) { e.place(l, at: p, in: home) }; return true }
}
