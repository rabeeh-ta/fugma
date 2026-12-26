import Foundation
import CoreGraphics

/// A drawing in SVG, such as an icon copied from a browser or a file from another program, as layers that can be put in a design.
/// Shapes, words, groups, clip paths, masks, pictures inside it, gradients and the usual blurs and shadows are read. What isn't is named in `skipped`.
/// Reading it needs no design and can be done on any thread.
public final class SVGDrawing: @unchecked Sendable {
  public struct Piece { public var path: CGPath, name: String, fill: [CGFloat]?, stroke: [CGFloat]?, weight: CGFloat, cap: Int, join: Int, evenOdd: Bool
    /// A gradient that takes the place of the colour, and words that take the place of the outline.
    public var fillShade: Shade?, strokeShade: Shade?, words: Words?, dash: [CGFloat] = [], miter: CGFloat = 4 }
  /// A gradient with its handles where they are in the drawing.
  public struct Shade { public var radial: Bool, stops: [([CGFloat], CGFloat)], from: CGPoint, to: CGPoint, side: CGPoint, kind: Int? = nil }     // `kind`: 3 turns around the middle, 4 spreads as a diamond
  /// One line of words. `at` brings its start on the baseline into the drawing.
  public struct Words { public var text: String, families: [String], size: CGFloat, weight: Int, italic: Bool, anchor: Int, spacing: CGFloat, at: CGAffineTransform }
  /// `skipped`: what was left out, in words.
  public let size: CGSize, skipped: Set<String>, name: String
  let layers: [SVGLayer]
  /// Everything that is drawn, without the groups around it. What fades a group fades its shapes here.
  public var pieces: [Piece] {
    var out: [Piece] = []
    func go(_ l: [SVGLayer], _ faint: CGFloat) { for k in l { switch k.kind { case .group(let i): go(i, faint * k.opacity); case .picture: break
      case .shape(var p): for v in [\Piece.fill, \Piece.stroke] where p[keyPath: v] != nil { p[keyPath: v]![3] *= faint * k.opacity }; p.name = k.name; out.append(p) } } }
    go(layers, 1); return out }

  /// Whether text looks like a drawing at all. Quick, so that a menu can ask.
  public static func isLikely(_ s: String) -> Bool { let t = s.prefix(4000); return t.range(of: "<svg", options: .caseInsensitive) != nil && s.range(of: "</svg>", options: [.caseInsensitive, .backwards]) != nil }
  public init(_ text: String, name: String = "") throws {
    let r = SVGReader(); layers = try Self.deep { let l = try r.read(text); Self.settle(l); return l }; size = r.size; skipped = r.left; self.name = String(name.prefix(200)) }
  /// A file. Older ones are not always in UTF-8.
  public convenience init(contentsOf u: URL) throws {
    let name = u.deletingPathExtension().lastPathComponent, bad = Refusal(message: "“\(name.prefix(40))” isn't a drawing that can be read")
    if let n = try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize, n >= SVGTree.largest { throw Refusal(message: "“\(name.prefix(40))” is too large. Import it in smaller parts") }
    guard let d = try? Data(contentsOf: u), let t = Self.text(d) else { throw bad }
    do { try self.init(t, name: name) } catch let r as Refusal { throw Refusal(message: "“\(name.prefix(40))”: \(r.message)") } }
  static func text(_ d: Data) -> String? {
    if d.starts(with: [0xff, 0xfe]) || d.starts(with: [0xfe, 0xff]) { return String(data: d, encoding: .utf16) }; if let s = String(data: d, encoding: .utf8) { return s }
    return String(data: d, encoding: d.prefix(200).range(of: Data("1252".utf8)) != nil ? .windowsCP1252 : .isoLatin1) }

  /// Things inside things can go deep, more than an ordinary thread has room for.
  private static func deep<T>(_ f: @escaping () throws -> T) throws -> T {
    var out: Result<T, Error>?; let done = DispatchSemaphore(value: 0), t = Thread { autoreleasepool { out = Result { try f() } }; done.signal() }
    t.stackSize = 64 << 20; t.qualityOfService = .userInitiated; t.start(); done.wait(); return try out!.get() }
  /// Works out the points of every shape, which takes the longest, on all cores.
  private static func settle(_ l: [SVGLayer]) {
    var all: [SVGLayer] = []; func go(_ l: [SVGLayer]) { for k in l { switch k.kind { case .group(let i): go(i); case .shape(let p) where p.words == nil: all.append(k); default: break } } }; go(l); let list = all
    DispatchQueue.concurrentPerform(iterations: list.count) { i in guard case .shape(let p) = list[i].kind else { return }
      var u = list[i].turn.inverted(), q = Shape(); guard let path = p.path.copy(using: &u) else { return }
      q.net = p.fill != nil && p.stroke != nil ? Network(open: path, evenOdd: p.evenOdd) : Network(path, evenOdd: p.evenOdd, filled: p.fill != nil)
      q.look.cap = p.cap; q.look.join = p.join; q.look.weight = p.stroke == nil ? 0 : p.weight; q.look.miter = p.miter; q.look.dash = p.dash; if !q.net.pieces.isEmpty { list[i].settled = Settled(q) } } }
}

/// One layer of a drawing. Where things lie is said in the drawing's own coordinates, however deep they are.
final class SVGLayer: @unchecked Sendable {
  /// A picture: the box it is drawn in, and which part of it shows.
  struct Picture { var photo: Photo, box: CGSize, mode = 2, crop = CGAffineTransform.identity }
  enum Kind { case group([SVGLayer]), shape(SVGDrawing.Piece), picture(Picture) }
  var name: String, kind: Kind
  /// How the layer is turned. A picture's says where it is as well.
  var turn: CGAffineTransform, opacity: CGFloat = 1, blend = 0, effects: [Effect] = []
  /// Set for a layer that masks those in front of it: 0 by what it covers, 1 by its outline, 2 by its brightness.
  var mask: Int?, settled: Settled?
  init(_ n: String, _ k: Kind, _ t: CGAffineTransform) { name = String(n.prefix(200)); kind = k; turn = t }
  var isPlain: Bool { opacity == 1 && blend == 0 && effects.isEmpty && mask == nil }
  var kids: [SVGLayer] { if case .group(let l) = kind { return l }; return [] }
}

extension Network {
  /// The points of an outline that is filled and has a line. Parts left open are filled as if they were closed, but get no line there.
  init(open path: CGPath, evenOdd: Bool) {
    self.init(path, evenOdd: evenOdd, filled: false); let shut = Set(areas.flatMap(\.loops).joined()); var loops = areas.first?.loops ?? [], i = 0
    while i < pieces.count { if shut.contains(i) { i += 1; continue }; var run = [i]; while i + 1 < pieces.count, !shut.contains(i + 1), pieces[i + 1].a == pieces[i].b { i += 1; run.append(i) }; i += 1
      if run.count > 1 || !pieces[run[0]].isStraight { loops.append(run) } }
    areas = loops.isEmpty ? [] : [Area(evenOdd: evenOdd, loops: loops)] }
}
