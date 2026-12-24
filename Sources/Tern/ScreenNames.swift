import AppKit
import FigCodec

/// Names above the screens on the canvas. Always the same size, cut to the width of the screen, gone when screens get tiny.
/// Moving the canvas only shifts one layer; pictures of the names are drawn on another thread.
final class ScreenNames {
  private struct Item { let node: Node, box: CGRect, name: String, dark: Bool }
  private struct Key: Hashable { let name: String, width: Int, tint: Int, dark: Bool }
  private final class Tag: CALayer { var key: Key?, node: Node? }
  let root = CALayer()
  var hidden = false { didSet { root.isHidden = hidden } }
  private var items: [Item] = [], tags: [ObjectIdentifier: Tag] = [:], spare: [Tag] = [], pictures: [Key: CGImage] = [:], asked = Set<Key>(), waiting = false, zoom: CGFloat = 0
  private weak var canvas: Canvas?
  private static let queue = DispatchQueue(label: "tern.names", qos: .userInitiated), height: CGFloat = 16
  private let still: [String: CAAction] = ["position": NSNull(), "bounds": NSNull(), "contents": NSNull(), "hidden": NSNull(), "sublayers": NSNull(), "onOrderIn": NSNull(), "onOrderOut": NSNull(), "transform": NSNull()]
  init(_ c: Canvas) { canvas = c; root.actions = still; root.anchorPoint = .zero }

  func clear() { items = []; for t in tags.values { t.removeFromSuperlayer() }; tags = [:]; zoom = 0 }
  /// Reads names and places again, soon. Many calls in a row are one reading.
  func changed() {
    guard !waiting else { return }; waiting = true
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak self] in guard let self else { return }; self.waiting = false; self.read() }
  }
  private func read() {
    guard let c = canvas, c.engine != nil, let p = c.page else { return clear() }
    var out: [Item] = []
    func light(_ n: Node, over l: CGFloat) -> CGFloat {
      (n.p.fills ?? []).reduce(l) { l, f in guard f.visible, f.type == 0, f.color.count > 3 else { return l }; let a = f.color[3] * f.opacity; return l * (1 - a) + (f.color[0] * 0.3 + f.color[1] * 0.59 + f.color[2] * 0.11) * a } }
    /// `l` is how light the ground behind the name is. Pages keep their own colours in both themes.
    func add(_ n: Node, _ depth: Int, _ l: CGFloat) {
      guard n.p.visible != false else { return }
      let t = n.p.type
      if t == "SECTION" { out.append(Item(node: n, box: n.pageFrame, name: n.p.name ?? "", dark: l < 0.5)); if depth < 4, let kids = n.ready { let l = light(n, over: l); for k in kids { add(k, depth + 1, l) } } }   // a section not drawn yet is read once it is
      else if ["FRAME", "SYMBOL", "INSTANCE"].contains(t) { out.append(Item(node: n, box: n.pageFrame, name: n.p.name ?? "", dark: l < 0.5)) }
    }
    let l = light(p, over: 0.9); for n in p.ready ?? [] { add(n, 0, l) }
    items = out; zoom = 0; update()
  }
  func update() {
    guard let c = canvas, !hidden else { return }
    CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
    root.position = CGPoint(x: -c.origin.x * c.zoom, y: -c.origin.y * c.zoom)
    let v = c.visiblePage.insetBy(dx: 0, dy: -30 / c.zoom)
    var keep = Set<ObjectIdentifier>(), taken: [CGRect] = []
    for i in items where i.box.width * c.zoom >= 60 && i.box.height * c.zoom >= 30 && v.intersects(i.box) {
      if keep.count >= 150 { break }
      let id = ObjectIdentifier(i.node), on = i.node === c.selected, over = i.node === c.hovered, room = i.box.width * c.zoom
      // Far out, a screen's name would lie on the name of the section it is in. The section comes first in the list and wins.
      let place = CGRect(x: i.box.minX * c.zoom, y: i.box.minY * c.zoom - Self.height - 4, width: min(room, 320, CGFloat(i.name.count) * 6.5), height: Self.height)
      if i.node.p.type == "SECTION" { taken.append(place.insetBy(dx: 0, dy: 1)) } else if !on, !over, taken.contains(where: { $0.intersects(place) }) { continue }
      let t = tags[id] ?? { let t = spare.popLast() ?? Tag(); t.actions = still; t.contentsGravity = .left; t.contentsScale = 2; t.masksToBounds = true; t.anchorPoint = .zero; t.contents = nil; t.key = nil; t.node = i.node; tags[id] = t; root.addSublayer(t); return t }()
      keep.insert(id)
      let key = Key(name: i.name, width: room > 320 ? 320 : Int(room / 12) * 12, tint: on || over ? 1 : 0, dark: i.dark)
      if t.key != key { if let im = pictures[key] { t.contents = im; t.key = key } else { ask(key) } }
      let w = t.contents.map { min(CGFloat(($0 as! CGImage).width) / 2, room) } ?? 0
      let f = CGRect(x: i.box.minX * c.zoom, y: i.box.minY * c.zoom - Self.height - 4, width: w, height: Self.height); if t.frame != f { t.frame = f }
    }
    for (id, t) in tags where !keep.contains(id) { t.removeFromSuperlayer(); t.contents = nil; t.node = nil; tags[id] = nil; if spare.count < 60 { spare.append(t) } }
  }
  private func ask(_ k: Key) {
    guard asked.insert(k).inserted else { return }
    let color = NSAppearance(named: k.dark ? .darkAqua : .aqua)!.resolve(k.tint == 1 ? UI.accent : UI.dim)
    let space = canvas?.window?.colorSpace?.cgColorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!     // the screen's own, so nothing is converted later
    Self.queue.async { [weak self] in
      let st = NSMutableParagraphStyle(); st.lineBreakMode = .byTruncatingTail
      let s = NSAttributedString(string: k.name.split(whereSeparator: \.isNewline).joined(separator: " "), attributes: [.font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: color, .paragraphStyle: st])
      let w = max(1, min(ceil(s.size().width) + 1, CGFloat(k.width)))
      let g = CGContext(data: nil, width: Int(w * 2), height: Int(Self.height * 2), bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
      if let g { g.scaleBy(x: 2, y: 2); NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: g, flipped: false); s.draw(with: NSRect(x: 0, y: 3, width: w, height: 13), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine]); NSGraphicsContext.restoreGraphicsState() }
      let im = g?.makeImage()
      DispatchQueue.main.async { guard let self else { return }; self.asked.remove(k); if self.pictures.count > 600 { self.pictures = [:] }; if let im { self.pictures[k] = im; self.soon() } }
    }
  }
  private var due = false
  private func soon() { guard !due else { return }; due = true; DispatchQueue.main.async { [weak self] in self?.due = false; self?.update() } }
  /// The screen whose name is under a point of the canvas view.
  func hit(_ p: CGPoint) -> Node? {
    guard !hidden else { return nil }; let q = CGPoint(x: p.x - root.position.x, y: p.y - root.position.y)
    return tags.values.first { $0.frame.insetBy(dx: -2, dy: -3).contains(q) && $0.contents != nil }?.node
  }
  var shown: [(String, CGRect)] { tags.values.compactMap { t in t.key.map { ($0.name, t.frame.offsetBy(dx: root.position.x, dy: root.position.y)) } }.sorted { ($0.1.minY, $0.1.minX) < ($1.1.minY, $1.1.minX) } }
}
extension NSAppearance { func resolve(_ c: NSColor) -> NSColor { var o = c; performAsCurrentDrawingAppearance { o = NSColor(cgColor: c.cgColor) ?? c }; return o } }
