import AppKit
import FigCodec

/// Layers go with the pointer while they are dragged. What moves is a picture of them, made beside the drawing, so it stays quick however much is in them.
/// The layers themselves stay where they are until they are let go. Until then the canvas leaves them out, except when a copy is dragged.
final class Lift {
  /// Whether anybody still wants the picture. Asked from another thread.
  private final class Ticket: @unchecked Sendable { private let lock = NSLock(); private var on = true; var isOn: Bool { lock.lock(); defer { lock.unlock() }; return on }; func drop() { lock.lock(); on = false; lock.unlock() } }
  private unowned let canvas: Canvas; private let root = CALayer(), sheet = CALayer(), cut = CALayer()
  private var nodes: [Node] = [], region = CGRect.null, ticket: Ticket?, by = CGPoint.zero, into: CGRect?, copies = false, away = false, turn = 0, times: CGFloat = 1, about = CGPoint.zero
  /// The picture is on the screen.
  private(set) var isUp = false
  /// More pixels than this are not worth the time. The picture is a little blurred then.
  private static let most: CGFloat = 16_000_000
  init(_ c: Canvas) {
    canvas = c; let still: [String: CAAction] = ["position": NSNull(), "bounds": NSNull(), "contents": NSNull(), "hidden": NSNull(), "sublayers": NSNull(), "transform": NSNull(), "mask": NSNull(), "onOrderIn": NSNull(), "onOrderOut": NSNull()]
    for l in [root, sheet, cut] { l.actions = still; l.anchorPoint = .zero }; cut.backgroundColor = .black; root.addSublayer(sheet) }

  /// A drag has begun. The picture follows when it is ready; until then the frame around the layers shows the way.
  func begin(_ l: [Node]) {
    clear(); guard let g = canvas.engine, !l.isEmpty, !canvas.wires, canvas.window != nil else { return }
    let v = canvas.visiblePage, all = l.reduce(CGRect.null) { $0.union($1.extent.applying($1.toPage)) }.intersection(v.insetBy(dx: -v.width / 2, dy: -v.height / 2)); guard all.width > 0, all.height > 0 else { return }
    // On whole pixels, so nothing gets softer while it moves.
    var scale = canvas.zoom * (canvas.window?.backingScaleFactor ?? 2); let n = all.width * all.height * scale * scale; if n > Self.most { scale *= sqrt(Self.most / n) }
    region = CGRect(x: floor(all.minX * scale) / scale, y: floor(all.minY * scale) / scale, width: ceil(all.width * scale + 1) / scale, height: ceil(all.height * scale + 1) / scale)
    nodes = l; let t = Ticket(), r = region; ticket = t
    g.aside { [weak self, g] in guard t.isOn, let im = g.second.sheet(l, r, scale: scale, pause: { g.breathe(); return t.isOn }) else { return }; DispatchQueue.main.async { if t.isOn { self?.show(im) } } } }
  private func show(_ im: CGImage) {
    CATransaction.begin(); CATransaction.setDisableActions(true); sheet.contents = im; sheet.bounds = CGRect(origin: .zero, size: region.size); if !isUp { canvas.lay(root); isUp = true }; place(); CATransaction.commit(); hide(!copies) }
  /// The pointer went on. `copies`: Option is held, so the layers stay as well. `into`: the frame that would cut them off, on the page.
  func move(_ d: CGPoint, copies c: Bool, into f: CGRect?) { by = d; copies = c; into = f; canvas.names.drift(c ? [] : nodes, d); guard isUp else { return }; place(); hide(!c) }
  /// The layers grow or shrink as one picture about a point of the page.
  func grow(_ k: CGFloat, _ o: CGPoint, into f: CGRect?) { times = k; about = o; into = f; canvas.names.drift(nodes, .zero, times: k, about: o); guard isUp else { return }; place(); hide(true) }
  private func place() {
    CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
    sheet.position = CGPoint(x: about.x + (region.minX - about.x) * times + by.x, y: about.y + (region.minY - about.y) * times + by.y); sheet.setAffineTransform(CGAffineTransform(scaleX: times, y: times)); if let f = into { cut.frame = f; if root.mask == nil { root.mask = cut } } else if root.mask != nil { root.mask = nil } }
  private func hide(_ on: Bool) {
    guard on != away, let g = canvas.engine else { return }; away = on; let l = nodes
    let areas = g.sync { () -> [CGRect] in g.painter.lifted = on ? Set(l.map(\.serial)) : []; return g.painter.affected(l.map { $0.extent.applying($0.toPage) }) }; canvas.invalidate(areas) }

  /// Let go, before anything is changed: from now on the canvas draws the layers again. The picture stays until it has.
  func land() { ticket?.drop(); ticket = nil; canvas.names.drift([], .zero); hide(false); guard isUp else { nodes = []; return }; turn += 1; wait(turn, 40) }
  private func wait(_ t: Int, _ left: Int) { DispatchQueue.main.asyncAfter(deadline: .now() + 1 / 60) { [weak self] in guard let self, t == turn else { return }; if canvas.idle || left == 0 { clear() } else { wait(t, left - 1) } } }
  /// Takes everything away at once.
  func clear() { ticket?.drop(); ticket = nil; turn += 1; if away { hide(false) }; nodes = []; into = nil; times = 1; about = .zero; by = .zero; guard isUp else { return }; isUp = false; canvas.lift(root); sheet.contents = nil; root.mask = nil }
  /// For the test driver.
  var text: String { isUp ? "picture \(Field.text(Double(region.width)))×\(Field.text(Double(region.height))) at \(Field.text(Double(sheet.position.x))),\(Field.text(Double(sheet.position.y)))\(times == 1 ? "" : " × " + Field.text(Double(times)))\(away ? ", layers left out" : "")\(into == nil ? "" : ", cut off")" : "no picture" }
}
