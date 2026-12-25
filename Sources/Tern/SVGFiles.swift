import AppKit
import FigCodec
import UniformTypeIdentifiers

/// SVG files next to pictures: placed, dropped on the canvas or pasted, they become layers. Where one picture is asked for, such as in a fill, there is no place for them.
extension Outside {
  private static let svg = NSPasteboard.PasteboardType(UTType.svg.identifier)
  static let dragged: [NSPasteboard.PasteboardType] = [.fileURL, .png, .tiff, svg]
  static func isDrawing(_ u: URL) -> Bool { UTType(filenameExtension: u.pathExtension)?.conforms(to: .svg) ?? false }
  var isDrawing: Bool { switch self { case .file(let u): return Self.isDrawing(u); case .data(let d): return Self.code(d) != nil } }
  /// What becomes layers of its own: pictures and drawings, in the order they come.
  static func layers(on b: NSPasteboard) -> [Outside] {
    let files = (b.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []; if !files.isEmpty { return files.filter { isPicture($0) || isDrawing($0) }.map { .file($0) } }
    if let d = b.data(forType: svg), code(d) != nil { return [.data(d)] }; return on(b) }
  /// The same question without reading any of it, for a menu or a drag.
  static func hasLayers(_ b: NSPasteboard) -> Bool { has(b) || b.availableType(from: [svg]) != nil || b.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true, .urlReadingContentsConformToTypes: [UTType.svg.identifier]]) }
  private static func code(_ d: Data) -> String? { guard d.count < 20_000_000, !d.starts(with: [0x89, 0x50]), !d.starts(with: [0xff, 0xd8]), let s = String(data: d, encoding: .utf8), SVGDrawing.isLikely(s) else { return nil }; return s }
  var title: String { if case .file(let u) = self { return u.lastPathComponent }; return isDrawing ? "The copied SVG" : "The copied picture" }
  func arrival() throws -> Arrival {
    if case .file(let u) = self, Self.isDrawing(u) { return .drawing(try SVGDrawing(contentsOf: u)) }; if case .data(let d) = self, let s = Self.code(d) { return .drawing(try SVGDrawing(s)) }; return .photo(try picture()) }
}

extension Editor {
  /// Reads pictures and drawings away from the window and puts them side by side, the first with its middle at a point of the page. All of it is one action.
  func place(_ l: [Outside], at p: CGPoint, in parent: Node, follows: Bool = false) {
    guard !l.isEmpty, let g = engine else { return }; let page = canvas.page
    DispatchQueue.global(qos: .userInitiated).async { var out: [Arrival] = [], bad: [(title: String, why: String)] = []
      for o in l { autoreleasepool { do { out.append(try o.arrival()) } catch { bad.append((o.title, (error as? Refusal)?.message ?? "“\(o.title.prefix(40))” can't be opened")) } } }
      let ready = out, wrong = bad
      DispatchQueue.main.async { guard self.engine === g, self.canvas.page === page else { return }; var done = false
        if !ready.isEmpty { self.land(in: parent, at: p) { g in let r = try g.scene.place(ready, at: p, in: parent, g.archive); done = true; return (r.0, r.1) }; if done, follows { self.follow() } }
        if let t = Self.told(done ? ready : [], wrong), done || ready.isEmpty, let v = self.root { Toast.show(t, .info, in: v) } } } }
  /// What to say once afterwards: what couldn't be read, and what a drawing had that has no place in a design.
  static func told(_ l: [Arrival], _ bad: [(title: String, why: String)]) -> String? {
    var t: [String] = []; if bad.count == 1 { t.append(bad[0].why) } else if bad.count > 1 { t.append("These can't be read: " + bad.prefix(3).map { String($0.title.prefix(40)) }.joined(separator: ", ") + (bad.count > 3 ? " and \(bad.count - 3) more" : "")) }
    let all = l.compactMap { a -> SVGDrawing? in if case .drawing(let d) = a { return d }; return nil }, left = Set(all.flatMap(\.skipped)).sorted()
    if !left.isEmpty { t.append("Left out of the \(all.count > 1 ? "SVGs" : "SVG"): " + left.prefix(6).joined(separator: ", ") + (left.count > 6 ? " and more" : "")) }
    return t.isEmpty ? nil : t.joined(separator: ". ") }
  /// Files, pictures, SVG code or words from another app, at a point of the page. False when there is nothing to use.
  func pasteOutside(at p: CGPoint) -> Bool {
    if pasteWords(svg: true, at: p) { return true }; let l = Outside.layers(on: Share.board); if l.isEmpty { return pasteWords(at: p) }
    if let n = canvas.taker(p) { place(l, at: p, in: n) }; return true }
}
