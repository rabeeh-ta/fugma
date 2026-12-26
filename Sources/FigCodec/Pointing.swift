import CoreGraphics
import Foundation

/// A prototype on the screen: what it tells about layers under a pointer, and does for it. The window is one, and so is a test.
public protocol PointerHost: AnyObject {
  associatedtype Mark
  func same(_ a: Mark, _ b: Mark) -> Bool
  /// Its links in the state that shows now.
  func links(of m: Mark) -> [Link]
  /// The state that a copy shows. nil for other layers.
  func state(of m: Mark) -> Int?
  /// Does one link. True when something happened.
  func does(_ l: Link, _ m: Mark) -> Bool
  /// Another number as soon as another screen shows.
  var turn: Int { get }
}

/// Which layers a pointer is on and pressed on, and what that starts. https://help.figma.com/hc/en-us/articles/360040035834 (Triggers)
/// A `way` is the layers under the pointer from the inside out, with their links.
public final class Pointing<Host: PointerHost> {
  public typealias Mark = Host.Mark
  public typealias Way = [(mark: Mark, links: [Link])]
  private unowned let host: Host
  /// `state`: what a copy under the pointer showed when that was looked at last.
  public private(set) var inside: [(mark: Mark, state: Int?)] = []
  public var pressed: [Mark] = []
  public init(_ h: Host) { host = h }
  public func isOn(_ m: Mark) -> Bool { inside.contains { host.same($0.mark, m) } }
  public func isPressed(_ m: Mark) -> Bool { pressed.contains { host.same($0, m) } }
  public func forget() { inside = []; pressed = [] }

  /// The pointer is on none but these now. `first` takes back what only lasts while it is there. False as soon as another screen shows.
  public func leave(allBut there: [Mark], first: () -> Void = {}) -> Bool {
    let t = host.turn, gone = inside.filter { i in !there.contains { host.same($0, i.mark) } }; inside.removeAll { i in !there.contains { host.same($0, i.mark) } }
    // By the state that shows now, which may be another one than when the pointer came.
    let links = gone.map { host.links(of: $0.mark).filter { $0.event == .leave } }; first()
    for (i, l) in zip(gone, links) { for x in l { _ = host.does(x, i.mark); if host.turn != t { return false } } }; return true }
  /// The pointer is on these. `new` is told the links of a layer it wasn't on before. nil as soon as another screen shows, else whether anything happened.
  public func enter(_ way: Way, new: (Link) -> Void = { _ in }) -> Bool? {
    let t = host.turn; var changed = false
    for (m, links) in way.reversed() {
      let known = inside.first { host.same($0.mark, m) }, shows = known == nil && links.isEmpty ? nil : host.state(of: m); guard known == nil ? !links.isEmpty || shows != nil : known!.state != shows else { continue }
      // A copy that changed its state under the pointer is hovered over in its new one as well. Nothing entered it again.
      if known == nil { inside.append((m, shows)) }; let begins: Set<Link.Event> = known == nil ? [.hover, .enter] : [.hover]
      for l in links {
        if begins.contains(l.event) { changed = host.does(l, m) || changed; if host.turn != t { return nil } }
        if let i = inside.firstIndex(where: { host.same($0.mark, m) }) { inside[i].state = host.state(of: m) }
        if known == nil { new(l) } } }
    return changed }
  /// Pressed on these. Each trigger finds the nearest layer that has it, and different ones all count: https://help.figma.com/hc/en-us/articles/360061175334 (Different triggers)
  public func down(_ way: Way) {
    pressed = way.map(\.mark); let t = host.turn
    for e in [Link.Event.down, .press] { guard let i = way.firstIndex(where: { $0.links.contains { $0.event == e } }) else { continue }; for l in way[i].links where l.event == e { _ = host.does(l, way[i].mark); if host.turn != t { return } } } }
  /// Let go on these. That counts wherever the button was pressed, as on an item of a menu that opened under the pointer. A click has to begin on the same layer.
  /// `last`: the place in the way of the layer that did something last, and `leads` whether its links lead anywhere. `stays` is false when another screen shows.
  public func up(_ way: Way) -> (stays: Bool, did: Bool, last: Int?, leads: Bool) {
    let was = pressed, t = host.turn; pressed = []; var did = false, last: Int?, leads = false
    for e in [Link.Event.up, .click] { guard let i = way.indices.first(where: { i in way[i].links.contains { $0.event == e } && (e == .up || was.contains { host.same($0, way[i].mark) }) }) else { continue }
      let mine = way[i].links.filter { $0.event == e }; for l in mine { did = host.does(l, way[i].mark) || did; if host.turn != t { return (false, did, i, false) } }
      if did { last = i; leads = mine.contains(where: \.leads) } }
    return (true, did, last, leads) }
}

/// Where "While hovering" or "While pressing" led: as soon as the pointer leaves the layer, or is let go of, it goes back from there.
public struct Visit<Mark> {
  public let event: Link.Event, mark: Mark
  /// The layer, as it was in the window. What was opened may well cover it.
  public let spot: CGRect
  public enum Back {
    /// To this screen, by the movement that led away from it.
    case screen(Int, Link.Action)
    /// This frame closes.
    case over(Int)
    /// The first of these frames takes the place of the second one again.
    case swap(Int, Int, Link.Action)
    /// Everything scrolls to where it was.
    case place(CGPoint, [(Mark, CGPoint)]) }
  public let back: Back
  public init(event e: Link.Event, mark m: Mark, spot s: CGRect, back b: Back) { event = e; mark = m; spot = s; back = b }
  private var isScreen: Bool { if case .screen = back { return true }; return false }
  /// Takes those that are over from the list, with all that came after them, and says what to go back from, one after the other. Another screen takes the rest along.
  public static func due(_ l: inout [Visit], _ over: (Visit) -> Bool) -> [Visit] {
    guard let i = l.firstIndex(where: over) else { return [] }; let gone = l[i...]; l.removeSubrange(i...); if let s = gone.first(where: \.isScreen) { return [s] }; return gone.reversed() }
}

extension Link.Action {
  /// The same movement the other way round.
  public var reversed: Link.Action {
    var a = self; let other = ["LEFT": "RIGHT", "RIGHT": "LEFT", "TOP": "BOTTOM", "BOTTOM": "TOP"], end = String(move.split(separator: "_").last ?? "")
    if move.hasPrefix("PUSH_FROM_"), let o = other[end] { a.move = "PUSH_FROM_" + o } else if move.contains("_FROM_") { a.move = move.replacingOccurrences(of: "_FROM_", with: "_OUT_TO_") } else if move.contains("_OUT_TO_") { a.move = move.replacingOccurrences(of: "_OUT_TO_", with: "_FROM_") }; return a }
}

/// "On drag": how far a pointer has pulled a transition along.
public struct Pull {
  /// The way of the pointer from the beginning of the transition to its end, in points of the window. `free`: every way counts, and only its length.
  public let from: CGPoint; public private(set) var way: CGVector; public let free: Bool
  /// From 0 to 1.
  public private(set) var share = 0.0
  /// Let go of here it goes on to the end, else back.
  public var completes: Bool { share > 0.5 }
  public init(from p: CGPoint, way w: CGVector, free f: Bool = false) { from = p; way = w; free = f }
  /// `size`: of the prototype in the window. `goes`: how far the layer that is dragged moves by itself, in points of the window, see `Stage.goes`.
  public init(from p: CGPoint, _ a: Link.Action, size z: CGSize, goes: CGVector?) {
    // What comes from the right goes to the left, and so does the finger.
    if let v = ["LEFT": CGVector(dx: z.width, dy: 0), "RIGHT": CGVector(dx: -z.width, dy: 0), "TOP": CGVector(dx: 0, dy: z.height), "BOTTOM": CGVector(dx: 0, dy: -z.height)][String(a.move.split(separator: "_").last ?? "")] { self.init(from: p, way: a.move.contains("_OUT_TO_") ? CGVector(dx: -v.dx, dy: -v.dy) : v) }
    // A layer that moves by itself is pulled along with the pointer, as the knob of a slider.
    else if let g = goes, hypot(g.dx, g.dy) > 4 { self.init(from: p, way: g) } else { self.init(from: p, way: CGVector(dx: z.width / 2, dy: 0), free: true) } }
  @discardableResult public mutating func move(to p: CGPoint) -> Double {
    let d = CGVector(dx: p.x - from.x, dy: p.y - from.y), l = hypot(way.dx, way.dy); share = l < 1 ? 1 : Double(min(max(free ? hypot(d.dx, d.dy) / l : (d.dx * way.dx + d.dy * way.dy) / (l * l), 0), 1)); return share }
  /// Whether somebody who moves like this means it: within 60 degrees of its way.
  public func suits(_ d: CGVector) -> Bool { free || way.dx * d.dx + way.dy * d.dy > 0.5 * hypot(way.dx, way.dy) * hypot(d.dx, d.dy) }
  /// The same direction over another distance.
  public mutating func reach(_ z: CGSize) { let l = hypot(way.dx, way.dy); guard !free, l > 0 else { return }; let far = abs(way.dx) > abs(way.dy) ? z.width : z.height; if far > 8 { way = CGVector(dx: way.dx / l * far, dy: way.dy / l * far) } }
  public mutating func reach(_ w: CGVector) { if !free, hypot(w.dx, w.dy) > 8 { way = w } }
}

extension Stage {
  /// How things are before `n` lets a copy show this state: the one it is in, which isn't always the layer that has the link.
  public func before(_ n: Node, showing to: Int) -> Before? { before(holder(n, to) ?? n) }
  /// How far this layer moves by that action, on the page, or else the one in it that moves most. nil when nothing does.
  public func goes(_ n: Node, _ a: Link.Action, ground: Int) -> CGVector? {
    guard let t = a.target else { return nil }; let top: Node, s: Stage
    switch a.kind {
    case .go: guard let i = scene.opens(t, seen: []), let q = try? Stage(scene, screen: i, ground: ground) else { return nil }; (top, s) = (screen, q)
    case .state: guard let c = holder(n, t), let q = try? Stage(scene, screen: t, ground: ground) else { return nil }; (top, s) = (c, q)
    default: return nil }
    // Layers with the same names on the way to them.
    var best: CGVector?, mine: CGVector?, left = 400; let o = top.pageFrame.origin, w = s.screen.pageFrame.origin
    func look(_ x: Node, _ y: Node, _ within: Bool) {
      left -= 1; guard left > 0 else { return }; let f = x.pageFrame, g = y.pageFrame, d = CGVector(dx: (g.midX - w.x) - (f.midX - o.x), dy: (g.midY - w.y) - (f.midY - o.y)), far = hypot(d.dx, d.dy) > 4
      if x === n, far { mine = d }; if within || x === n, x !== top, far, best.map({ hypot($0.dx, $0.dy) < hypot(d.dx, d.dy) }) ?? true { best = d }
      var spare = y.children; for c in x.children where c.p.visible != false { if let i = spare.firstIndex(where: { $0.p.name == c.p.name && $0.p.type == c.p.type }) { look(c, spare.remove(at: i), within || x === n) } } }
    look(top, s.screen, false); return mine ?? best }
}
