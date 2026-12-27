import AppKit
import FigCodec

/// Names above the screens on the canvas. Always the same size, cut to the width of the screen, gone when screens get tiny.
/// Who gets a name when there is little room: outer sections always, on a plate where the name lies on something else. What is inside
/// a section waits until its name fits into the gap above it. What is selected or under the pointer always has its name.
/// Moving the canvas only shifts one layer; pictures of the names are drawn on another thread.
final class ScreenNames {
  /// `gap` is the free height above the box, on the page. `deep` counts the sections around it.
  private struct Item { let node: Node; var box: CGRect; let name: String, ground: CGFloat, deep: Int, section, part: Bool; var gap: CGFloat }
  /// Width 0 is a name that is not cut.
  private struct Key: Hashable { let name: String; var width: Int; let on, dark, firm, plate, part: Bool, scale: Int }
  private final class Tag: CALayer { var key: Key?, node: Node?, reach: CGFloat = 0 }
  let root = CALayer()
  var hidden = false { didSet { root.isHidden = hidden; placed() } }
  /// The names stand somewhere else, and there may be other ones.
  var placed: () -> Void = {}, renewed: () -> Void = {}
  /// The page itself is dark, whatever the theme of the app is.
  private(set) var darkPage = false
  private var items: [Item] = [], tags: [ObjectIdentifier: Tag] = [:], spare: [Tag] = [], pictures: [Key: CGImage] = [:], long: [String: CGFloat] = [:], asked = Set<Key>(), waiting = false
  private weak var canvas: Canvas?
  private static let queue = DispatchQueue(label: "tern.names", qos: .userInitiated), height: CGFloat = 16, pad: CGFloat = 5
  private let still: [String: CAAction] = ["position": NSNull(), "bounds": NSNull(), "contents": NSNull(), "hidden": NSNull(), "sublayers": NSNull(), "onOrderIn": NSNull(), "onOrderOut": NSNull(), "transform": NSNull(), "zPosition": NSNull(), "contentsScale": NSNull()]
  init(_ c: Canvas) { canvas = c; root.actions = still; root.anchorPoint = .zero }

  func clear() { items = []; for t in tags.values { t.removeFromSuperlayer() }; tags = [:]; placed() }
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
    /// `l` is how light the ground behind the names is. Pages keep their own colours in both themes.
    func add(_ kids: [Node], _ deep: Int, _ l: CGFloat, top: CGFloat?) {
      var row: [Item] = []
      for n in kids where n.p.visible != false {
        // Neither groups nor instances: "We don't show names for regular layers, so it made sense that instances be treated similarly to regular layers rather than components": https://forum.figma.com/ask-the-community-7/why-isn-t-the-name-of-an-instance-being-displayed-34665
        guard let t = n.p.type, ["SECTION", "FRAME", "SYMBOL"].contains(t), !n.isGroup else { continue }; let f = n.pageFrame
        row.append(Item(node: n, box: f, name: Editor.shown(name: n), ground: l, deep: deep, section: t == "SECTION", part: t != "SECTION" && Editor.isComponent(n, c.engine), gap: top.map { max(0, f.minY - $0) } ?? .infinity)) }
      // The nearest neighbour above. Neighbours that lie over the box itself don't count: zooming in would never make room.
      let ends = row.map(\.box).sorted { $0.maxY < $1.maxY }
      for i in row.indices {
        let b = row[i].box; var lo = 0, hi = ends.count; while lo < hi { let m = (lo + hi) / 2; if ends[m].maxY <= b.minY { lo = m + 1 } else { hi = m } }
        var k = lo - 1; while k >= 0, b.minY - ends[k].maxY < row[i].gap { if ends[k].minX < b.maxX, ends[k].maxX > b.minX { row[i].gap = b.minY - ends[k].maxY; break }; k -= 1 } }
      out += row
      if deep < 5 { for i in row where i.section { if let k = i.node.ready { add(k, deep + 1, light(i.node, over: l), top: i.box.minY) } } }     // a section not drawn yet is read once it is
    }
    let l = light(p, over: 0.9); add(p.ready ?? [], 0, l, top: nil); darkPage = l < 0.5; c.tone(dark: darkPage)
    // Whoever comes first gets the room: outer sections, inner sections, screens.
    func rank(_ i: Item) -> Int { i.section ? i.deep : 9 }
    items = out.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element); update(); renewed()
  }
  /// Names go along with screens that are dragged, before those have moved.
  private var adrift = Set<ObjectIdentifier>(), drifted = CGPoint.zero, swollen: CGFloat = 1, round = CGPoint.zero
  func drift(_ l: [Node], _ d: CGPoint, times k: CGFloat = 1, about o: CGPoint = .zero) {
    if l.isEmpty { if !adrift.isEmpty { adrift = []; update() }; return }
    if adrift.isEmpty { adrift = Set(items.lazy.map(\.node).filter { n in l.contains { $0 === n || n.isInside($0) } }.map(ObjectIdentifier.init)); if adrift.isEmpty { return } }; drifted = d; swollen = k; round = o; update() }
  /// Runs on every frame while the canvas moves.
  func update() {
    guard let c = canvas, !hidden else { return }
    CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
    let z = c.zoom, scale = c.density, h = Self.height
    func whole(_ v: CGFloat) -> CGFloat { (v * scale).rounded() / scale }       // between pixels, letters are blurred
    root.position = CGPoint(x: whole(-c.origin.x * z), y: whole(-c.origin.y * z))
    let v = c.visiblePage.insetBy(dx: 0, dy: -30 / z), marked = Set(((c.hovered.map { [$0] } ?? []) + c.selection).map(ObjectIdentifier.init))
    var keep = Set<ObjectIdentifier>(), taken: [CGRect] = []; let few = marked.count <= 20
    for i in items {
      let id = ObjectIdentifier(i.node); var i = i; if adrift.contains(id) { let f = swollen == 1 ? CGRect.zero : i.node.pageFrame; i.box = i.box.offsetBy(dx: drifted.x + (f.minX - round.x) * (swollen - 1), dy: drifted.y + (f.minY - round.y) * (swollen - 1)); i.gap = .infinity }; guard v.intersects(i.box) else { continue }
      let on = !marked.isEmpty && marked.contains(id), room = i.box.width * z, tall = i.box.height * z, outer = i.deep == 0 && i.section, gap = i.gap * z
      guard on || (keep.count < 150 && (outer ? room >= 40 && tall >= 16 : Sight.named(width: room, height: tall, name: long[i.name] ?? CGFloat(i.name.count) * 6.5)) && (i.deep == 0 || gap >= 10)) else { continue }
      // A name moves a little closer to its box where that keeps it off what is above.
      let full = long[i.name], need = full ?? CGFloat(i.name.count) * 6.5; var limit = min(320, room); if on, need > room { limit = max(limit, min(320, free(i, z, few))) }; let x = whole(i.box.minX * z), top = i.box.minY * z
      var place = CGRect(x: x, y: whole(top - min(max(gap, h), h + 4)), width: min(room, limit, full ?? CGFloat(i.name.count) * 6.5), height: h), within = false
      if taken.contains(where: { $0.intersects(place.insetBy(dx: 0, dy: 2.5)) }) { if on { within = true; limit = max(24, min(limit, room - 2 * Self.pad - 8)); place.origin = CGPoint(x: x + Self.pad + 4, y: whole(top + 4)) } else { continue } }     // the outer name stays, this one goes into its box
      if !within { taken.append(place.insetBy(dx: 0, dy: 2.5)) }
      let t = tags[id] ?? { let t = spare.popLast() ?? Tag(); t.actions = still; t.contentsGravity = .left; t.masksToBounds = true; t.anchorPoint = .zero; t.contents = nil; t.key = nil; t.node = i.node; tags[id] = t; root.addSublayer(t); return t }()
      keep.insert(id)
      let middling = i.ground > 0.3 && i.ground < 0.7, plate = within || gap < 10 || (on && (middling || min(need, limit) > room))
      let key = Key(name: i.name, width: full.map { $0 <= limit } == true ? 0 : max(12, Int(limit / 12) * 12), on: on, dark: i.ground < 0.5, firm: middling, plate: plate, part: i.part, scale: Int(scale))
      if t.key != key { if let im = pictures[key] { t.contents = im; t.contentsScale = scale; t.key = key } else { ask(key) } }
      let bleed = t.key?.plate == true ? Self.pad : 0, wide = t.contents.map { CGFloat(($0 as! CGImage).width) / t.contentsScale } ?? 0
      let f = CGRect(x: place.minX - bleed, y: place.minY, width: on || bleed > 0 ? wide : min(wide, whole(room)), height: h); if t.frame != f { t.frame = f }
      t.reach = within ? 0 : x + room; let up: CGFloat = on ? 2 : bleed > 0 ? 1 : 0; if t.zPosition != up { t.zPosition = up }
    }
    for (id, t) in tags where !keep.contains(id) { t.removeFromSuperlayer(); t.contents = nil; t.node = nil; t.key = nil; tags[id] = nil; if spare.count < 60 { spare.append(t) } }
    placed()
  }
  /// How wide the name of a selected screen can be before it reaches the next screen or that one's name. With many selected, every name keeps to its own screen.
  private func free(_ i: Item, _ z: CGFloat, _ few: Bool) -> CGFloat {
    guard few else { return 0 }; let top = i.box.minY - (Self.height + 6) / z; var end = CGFloat.infinity
    for o in items where o.box.minX > i.box.minX && o.box.minX < end && o.node !== i.node && o.box.minY - (Self.height + 6) / z < i.box.minY && o.box.maxY > top && !i.box.contains(o.box) { end = o.box.minX }
    return (end - i.box.minX) * z - 2 * Self.pad - 4 }
  private func ask(_ k: Key) {
    guard asked.insert(k).inserted else { return }
    let look = NSAppearance(named: k.dark ? .darkAqua : .aqua)!, color = look.resolve(k.part ? UI.part : k.on ? UI.accent : k.firm ? UI.ink : UI.dim), back = look.resolve(UI.panel)
    let space = canvas?.window?.colorSpace?.cgColorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!     // the screen's own, so nothing is converted later
    Self.queue.async { [weak self] in
      let st = NSMutableParagraphStyle(); st.lineBreakMode = .byTruncatingTail
      let s = NSAttributedString(string: k.name.split(whereSeparator: \.isNewline).joined(separator: " "), attributes: [.font: UI.font(11, .medium), .foregroundColor: color, .paragraphStyle: st])
      let full = max(1, ceil(s.size().width) + 1), w = k.width == 0 ? full : min(full, CGFloat(k.width)), pad = k.plate ? Self.pad : 0, z = CGFloat(k.scale)
      let g = CGContext(data: nil, width: Int((w + 2 * pad) * z), height: Int(Self.height * z), bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
      if let g { g.scaleBy(x: z, y: z); NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: g, flipped: false)
        if k.plate { back.setFill(); NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: w + 2 * pad, height: Self.height), xRadius: 4, yRadius: 4).fill() }
        s.draw(with: NSRect(x: pad, y: 3, width: w, height: 13), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine]); NSGraphicsContext.restoreGraphicsState() }
      let im = g?.makeImage()
      DispatchQueue.main.async {
        guard let self else { return }; self.asked.remove(k); if self.pictures.count > 600 { self.pictures = [:]; self.long = [:] }
        if let im { self.long[k.name] = full; self.pictures[k] = im; if w == full { var q = k; q.width = 0; self.pictures[q] = im }; self.soon() } }
    }
  }
  private var due = false
  private func soon() { guard !due else { return }; due = true; DispatchQueue.main.async { [weak self] in self?.due = false; self?.update() } }
  /// The screen whose name is under a point of the canvas view.
  /// The layers whose names are shown, or would be at another zoom.
  var layers: [Node] { items.map(\.node) }
  /// Where the name of a layer stands in the canvas view.
  func place(of n: Node) -> CGRect? { tags[ObjectIdentifier(n)]?.frame.offsetBy(dx: root.position.x, dy: root.position.y) }
  func hit(_ p: CGPoint) -> Node? {
    guard !hidden else { return nil }; let q = CGPoint(x: p.x - root.position.x, y: p.y - root.position.y)
    return tags.values.filter { let f = $0.frame.insetBy(dx: -2, dy: -3); return $0.contents != nil && f.contains(q) && q.x <= $0.reach }.max { $0.zPosition < $1.zPosition }?.node
  }
  var shown: [(String, CGRect)] { tags.values.compactMap { t in t.key.map { ($0.name, t.frame.offsetBy(dx: root.position.x, dy: root.position.y)) } }.sorted { ($0.1.minY, $0.1.minX) < ($1.1.minY, $1.1.minX) } }
}
extension NSAppearance { func resolve(_ c: NSColor) -> NSColor { var o = c; performAsCurrentDrawingAppearance { o = NSColor(cgColor: c.cgColor) ?? c }; return o } }
