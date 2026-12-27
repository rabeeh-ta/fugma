import Foundation
import os
import CoreGraphics

public typealias GUID = UInt64
public struct Paint { public init() {}; public var type = 0, opacity: CGFloat = 1, visible = true, blend = 1, scaleMode = 2, scale: CGFloat = 1
  public var color: [CGFloat] = [0, 0, 0, 1], stops: [([CGFloat], CGFloat)] = [], transform = CGAffineTransform.identity, image: String?, colorVar: GUID?, imageWidth: CGFloat = 0, adjust: [Float]?, pattern: Pattern?, stopVars: [(Int, GUID)]?, gif: Gif? }
public struct Effect { public init() {}; public var type = 0, offset = CGPoint.zero, radius: CGFloat = 0, visible = true, color: [CGFloat] = [0, 0, 0, 0.25]
  public var spread: CGFloat = 0, behind = false, extra: EffectExtra?, vars: [(UInt8, GUID)]?
  /// How it mixes with what is behind it, numbered as in `Blend`.
  public var blend = 1 }
/// `style` names the fill of one region of a vector, in the layer's `styleTable`. 0 is the fill of the layer.
public struct PathRef { public var blob = -1, evenOdd = false, style: UInt32 = 0 }
public struct Glyph { public var blob = -1, position = CGPoint.zero, size: CGFloat = 0, char = 0, style = -1, rotation: CGFloat = 0, emoji: [Int] = [] }
public struct PropRef { var def: GUID = 0, field = "" }
public struct PropValue { /// The variable that decides it.
  var follow: GUID?, bool: Bool?, text: String?, guid: GUID?, glyphs: [Glyph]?, styles: [Int]?, table: [Int: [Paint]]? }

/// Copy-on-write handle: thousands of copies of one component share a single record until one differs.
@dynamicMemberLookup public struct Props {
  init(_ d: PropsData) { box = Box(d) }
  final class Box { var d: PropsData; init(_ d: PropsData) { self.d = d } }
  private var box = Box(PropsData())
  public init() {}
  public subscript<T>(dynamicMember k: WritableKeyPath<PropsData, T>) -> T {
    @inline(__always) get { box.d[keyPath: k] }
    @inline(__always) _modify { if !isKnownUniquelyReferenced(&box) { box = Box(box.d) }; yield &box.d[keyPath: k] }
  }
  // The values read most. Written out, because a lookup by key path from another module is many times slower.
  public var guid: GUID? { get { box.d.guid } _modify { own(); yield &box.d.guid } }
  public var type: String? { get { box.d.type } _modify { own(); yield &box.d.type } }
  public var name: String? { get { box.d.name } _modify { own(); yield &box.d.name } }
  public var visible: Bool? { get { box.d.visible } _modify { own(); yield &box.d.visible } }
  public var opacity: CGFloat? { get { box.d.opacity } _modify { own(); yield &box.d.opacity } }
  public var blend: Int? { get { box.d.blend } _modify { own(); yield &box.d.blend } }
  public var size: CGSize? { get { box.d.size } _modify { own(); yield &box.d.size } }
  public var transform: CGAffineTransform? { get { box.d.transform } _modify { own(); yield &box.d.transform } }
  public var fills: [Paint]? { get { box.d.fills } _modify { own(); yield &box.d.fills } }
  public var strokes: [Paint]? { get { box.d.strokes } _modify { own(); yield &box.d.strokes } }
  public var effects: [Effect]? { get { box.d.effects } _modify { own(); yield &box.d.effects } }
  public var mask: Bool? { get { box.d.mask } _modify { own(); yield &box.d.mask } }
  /// Locked: a press on the canvas goes past it.
  public var pinned: Bool? { get { box.d.pinned } _modify { own(); yield &box.d.pinned } }
  public var strokeWeight: CGFloat? { get { box.d.strokeWeight } _modify { own(); yield &box.d.strokeWeight } }
  public var noClip: Bool? { get { box.d.noClip } _modify { own(); yield &box.d.noClip } }
  private mutating func own() { if !isKnownUniquelyReferenced(&box) { box = Box(box.d) } }
  mutating func enlarge(_ k: CGFloat) { if !isKnownUniquelyReferenced(&box) { box = Box(box.d) }; box.d.enlarge(k) }
  /// Forgets outlines that were drawn for another shape than the one `o` gives.
  mutating func shed(_ o: Props) {
    let p = box.d, n = o.box.d; guard p.fillGeo != nil || p.strokeGeo != nil, Painter.boxes.contains(p.type ?? "") else { return }
    func differs(_ a: CGSize?, _ b: CGSize?) -> Bool { guard let a, let b else { return false }; return abs(a.width - b.width) + abs(a.height - b.height) > 0.01 }
    let shape = differs(p.size, n.size) || (n.radii != nil && n.radii != p.radii), line = shape || (n.strokeWeight != nil && n.strokeWeight != p.strokeWeight) || (n.strokeAlign != nil && n.strokeAlign != p.strokeAlign) || n.sides != nil || (n.sided != nil && n.sided != p.sided)
    guard line else { return }; if !isKnownUniquelyReferenced(&box) { box = Box(box.d) }
    if shape { box.d.fillGeo = nil }; box.d.strokeGeo = nil
  }
  /// Lengths that were worked out for a layer in a copy, above all in a scaled one: strokes, corners, gaps, padding, effects, letters. They are what the component
  /// and the changes in the copy say, times how much larger it is drawn, and Tern works that out itself. Read from here they would hide every later change.
  mutating func forgetLengths() {
    let p = box.d; guard p.strokeWeight != nil || p.radii != nil || p.sides != nil || p.gap != nil || p.flow != nil || p.effects != nil || p.fontSize != nil else { return }
    if !isKnownUniquelyReferenced(&box) { box = Box(box.d) }; box.d.strokeWeight = nil; box.d.radii = nil; box.d.sides = nil; box.d.gap = nil; box.d.flow = nil; box.d.effects = nil; box.d.fontSize = nil }
  /// The very same values, not just equal ones.
  func same(_ o: Props) -> Bool { box === o.box }
  mutating func merge(_ o: Props) { if !isKnownUniquelyReferenced(&box) { box = Box(box.d) }; box.d.merge(o.box.d) }
}
/// Values that few layers have are kept in parts of their own, so that a layer stays small and copying one costs little. Parts are shared until one differs.
protocol Part { init() }
final class Shared<T: Part> { var v: T; init(_ v: T) { self.v = v } }
extension Optional {
  @inline(__always) mutating func own<T: Part>() -> Shared<T> where Wrapped == Shared<T> {
    if self == nil { self = Shared(T()) } else if !isKnownUniquelyReferenced(&self) { self = Shared(self!.v) }
    return self! }
}
/// Words and how they are set.
struct WordPart: Part { var text: String?, charStyles: [Int]?, styleTable: [Int: [Paint]]?, glyphs: [Glyph]?, decorations: [Decoration]?, font: [String]?, fontSize: CGFloat?, hangs: Bool?, lineLook: LineLook?, lineLooks: [Int: LineLook]?
  mutating func merge(_ o: WordPart) {
    if let v = o.hangs { hangs = v }
    if let v = o.lineLook { lineLook = lineLook.map { var l = $0; l.merge(v); return l } ?? v }
    if let v = o.lineLooks { lineLooks = v } else if o.charStyles != nil || o.styleTable != nil { lineLooks = nil }
    if let v = o.font { font = v }
    if let v = o.fontSize { fontSize = v }
    if let v = o.decorations { decorations = v }
    if let v = o.text { text = v }
    if let v = o.charStyles { charStyles = v }
    if let v = o.styleTable { styleTable = v }
    if let v = o.glyphs { glyphs = v } } }
/// Everything about lines, masks and rounded shapes that is not the usual.
struct LinePart: Part { var strokeAlign: UInt8?, strokeCap: UInt8?, strokeJoin: UInt8?, sided: Bool?, maskType: UInt8?, maskOutline: Bool?, smoothing: Float?, sides: [CGFloat]?, dash: [CGFloat]?, arc: [CGFloat]?, rough: Rough?, miter: CGFloat?
  mutating func merge(_ o: LinePart) {
    if let v = o.miter { miter = v }
    if let v = o.strokeAlign { strokeAlign = v }
    if let v = o.strokeCap { strokeCap = v }
    if let v = o.strokeJoin { strokeJoin = v }
    if let v = o.sided { sided = v }
    if let v = o.sides { sides = sides.map { old in (0..<4).map { v[$0].isNaN ? old[$0] : v[$0] } } ?? v }
    if let v = o.dash { dash = v }
    if let v = o.maskType { maskType = v }
    if let v = o.maskOutline { maskOutline = v }
    if let v = o.smoothing { smoothing = v }
    if let v = o.rough { rough = rough.map(v.over) ?? v }
    if let v = o.arc { arc = v } } }
/// How contents are arranged.
struct SeatPart: Part { var stack: Int?, gap: CGFloat?, flow: Flow?
  mutating func merge(_ o: SeatPart) {
    if let v = o.stack { stack = v }
    if let v = o.gap { gap = v }
    if let v = o.flow { flow = flow.map { v.over($0) } ?? v } } }
/// Outlines from the file.
struct ShapePart: Part { var fillGeo: [PathRef]?, strokeGeo: [PathRef]?, geoScale: CGFloat? }
/// What only component copies, main components and pages have. Merging takes just three of these along.
struct CopyPart: Part { var symbol: GUID?, swapped: GUID?, overrides: RawList?, derived: RawList?, path: [GUID]?, overrideKey: GUID?, styleID: Int?, background: [CGFloat]?, copies: [Copies]?, factor: CGFloat?, assigns: [GUID: PropValue]?, refs: [PropRef]?, defs: [GUID: PropValue]?, vars: Shared<VarPart>?, turnsAbout: CGPoint?, sizeStands = false, sizeSaid: CGSize? }
/// Modes a layer chooses for sets of variables, and the variables that decide its numbers and words. See Modes.
struct VarPart: Part { var modes: [GUID: GUID]?, binds: [UInt8: GUID]?, times: [UInt8: CGFloat]?, textStyle: GUID?, words: [UInt8: Modes.Value]?, moved = false
  /// The size it had before a variable gave it another one: what is in it was put in place for that.
  var sizeWas: CGSize?
  /// Variant properties that follow variables, and the component the file has for a copy that shows another one now.
  var follows: [VariantLink]?, stood: GUID?
  /// The copies around it know it as the variant that shows.
  var agreed = false }

/// Every field is optional so the same type describes nodes, overrides and derived data.
public struct PropsData {
  public var type: String?, name: String?, fills: [Paint]?, strokes: [Paint]?, effects: [Effect]?, radii: [CGFloat]?
  private var wordPart: Shared<WordPart>?, linePart: Shared<LinePart>?, seatPart: Shared<SeatPart>?, shapePart: Shared<ShapePart>?, copyPart: Shared<CopyPart>?
  // Numbers stand next to one byte of marks that says which are there: an optional number would take twice the room.
  private var guidValue: GUID = 0, opacityValue: CGFloat = 0, sizeValue = CGSize.zero, transformValue = CGAffineTransform.identity, weightValue: CGFloat = 0, fillStyleValue: GUID = 0, strokeStyleValue: GUID = 0
  private var marks: UInt8 = 0, blendValue: UInt8 = 0
  public var visible: Bool?, noClip: Bool?, resizeToFit: Bool?, mask: Bool?, pinned: Bool?, ownCorners: Bool?
  /// Placed by hand inside a frame that arranges its other layers.
  public var absolute: Bool?
  public init() {}
  @inline(__always) private func has(_ b: UInt8) -> Bool { marks & b != 0 }
  @inline(__always) private mutating func mark(_ b: UInt8, _ on: Bool) { if on { marks |= b } else { marks &= ~b } }
  public var guid: GUID? { @inline(__always) get { has(1) ? guidValue : nil } set { mark(1, newValue != nil); guidValue = newValue ?? 0 } }
  public var opacity: CGFloat? { @inline(__always) get { has(2) ? opacityValue : nil } set { mark(2, newValue != nil); opacityValue = newValue ?? 0 } }
  public var size: CGSize? { @inline(__always) get { has(4) ? sizeValue : nil } set { mark(4, newValue != nil); sizeValue = newValue ?? .zero } }
  public var transform: CGAffineTransform? { @inline(__always) get { has(8) ? transformValue : nil } set { mark(8, newValue != nil); transformValue = newValue ?? .identity } }
  public var strokeWeight: CGFloat? { @inline(__always) get { has(16) ? weightValue : nil } set { mark(16, newValue != nil); weightValue = newValue ?? 0 } }
  public var fillStyle: GUID? { @inline(__always) get { has(32) ? fillStyleValue : nil } set { mark(32, newValue != nil); fillStyleValue = newValue ?? 0 } }
  public var strokeStyle: GUID? { @inline(__always) get { has(64) ? strokeStyleValue : nil } set { mark(64, newValue != nil); strokeStyleValue = newValue ?? 0 } }
  /// Kinds of blending number about twenty. Anything a damaged file makes up is as unknown as 255.
  public var blend: Int? { @inline(__always) get { has(128) ? Int(blendValue) : nil } set { mark(128, newValue != nil); blendValue = UInt8(clamping: newValue ?? 0) } }
  public var text: String? { @inline(__always) get { wordPart?.v.text } set { if newValue == nil, wordPart == nil { return }; wordPart.own().v.text = newValue } }
  public var charStyles: [Int]? { @inline(__always) get { wordPart?.v.charStyles } set { if newValue == nil, wordPart == nil { return }; wordPart.own().v.charStyles = newValue } }
  public var styleTable: [Int: [Paint]]? { @inline(__always) get { wordPart?.v.styleTable } set { if newValue == nil, wordPart == nil { return }; wordPart.own().v.styleTable = newValue } }
  public var glyphs: [Glyph]? { @inline(__always) get { wordPart?.v.glyphs } set { if newValue == nil, wordPart == nil { return }; wordPart.own().v.glyphs = newValue } }
  public var decorations: [Decoration]? { @inline(__always) get { wordPart?.v.decorations } set { if newValue == nil, wordPart == nil { return }; wordPart.own().v.decorations = newValue } }
  var lineLook: LineLook? { @inline(__always) get { wordPart?.v.lineLook } set { if newValue == nil, wordPart == nil { return }; wordPart.own().v.lineLook = newValue } }
  var lineLooks: [Int: LineLook]? { @inline(__always) get { wordPart?.v.lineLooks } set { if newValue == nil, wordPart == nil { return }; wordPart.own().v.lineLooks = newValue } }
  public var font: [String]? { @inline(__always) get { wordPart?.v.font } set { if newValue == nil, wordPart == nil { return }; wordPart.own().v.font = newValue } }
  public var fontSize: CGFloat? { @inline(__always) get { wordPart?.v.fontSize } set { if newValue == nil, wordPart == nil { return }; wordPart.own().v.fontSize = newValue } }
  /// Quotation marks, bullets or numbers may stand outside the box.
  public var hangs: Bool? { @inline(__always) get { wordPart?.v.hangs } set { if newValue == nil, wordPart == nil { return }; wordPart.own().v.hangs = newValue } }
  public var strokeAlign: UInt8? { @inline(__always) get { linePart?.v.strokeAlign } set { if newValue == nil, linePart == nil { return }; linePart.own().v.strokeAlign = newValue } }
  public var strokeCap: UInt8? { @inline(__always) get { linePart?.v.strokeCap } set { if newValue == nil, linePart == nil { return }; linePart.own().v.strokeCap = newValue } }
  public var strokeJoin: UInt8? { @inline(__always) get { linePart?.v.strokeJoin } set { if newValue == nil, linePart == nil { return }; linePart.own().v.strokeJoin = newValue } }
  /// How far a pointed corner may reach, in strokes. 4 unless the layer says otherwise.
  public var miter: CGFloat? { @inline(__always) get { linePart?.v.miter } set { if newValue == nil, linePart == nil { return }; linePart.own().v.miter = newValue } }
  public var sided: Bool? { @inline(__always) get { linePart?.v.sided } set { if newValue == nil, linePart == nil { return }; linePart.own().v.sided = newValue } }
  public var maskType: UInt8? { @inline(__always) get { linePart?.v.maskType } set { if newValue == nil, linePart == nil { return }; linePart.own().v.maskType = newValue } }
  public var maskOutline: Bool? { @inline(__always) get { linePart?.v.maskOutline } set { if newValue == nil, linePart == nil { return }; linePart.own().v.maskOutline = newValue } }
  public var smoothing: Float? { @inline(__always) get { linePart?.v.smoothing } set { if newValue == nil, linePart == nil { return }; linePart.own().v.smoothing = newValue } }
  /// Stroke weights in the order top, right, bottom, left. NaN where not set.
  public var sides: [CGFloat]? { @inline(__always) get { linePart?.v.sides } set { if newValue == nil, linePart == nil { return }; linePart.own().v.sides = newValue } }
  public var dash: [CGFloat]? { @inline(__always) get { linePart?.v.dash } set { if newValue == nil, linePart == nil { return }; linePart.own().v.dash = newValue } }
  public var arc: [CGFloat]? { @inline(__always) get { linePart?.v.arc } set { if newValue == nil, linePart == nil { return }; linePart.own().v.arc = newValue } }
  /// What makes its line more than a plain one, see Rough.
  public var rough: Rough? { @inline(__always) get { linePart?.v.rough } set { if newValue == nil, linePart == nil { return }; linePart.own().v.rough = newValue } }
  public var stack: Int? { @inline(__always) get { seatPart?.v.stack } set { if newValue == nil, seatPart == nil { return }; seatPart.own().v.stack = newValue } }
  public var gap: CGFloat? { @inline(__always) get { seatPart?.v.gap } set { if newValue == nil, seatPart == nil { return }; seatPart.own().v.gap = newValue } }
  /// How the layer arranges what is in it and how it is arranged itself. nil when the file says nothing about it.
  public var flow: Flow? { @inline(__always) get { seatPart?.v.flow } set { if newValue == nil, seatPart == nil { return }; seatPart.own().v.flow = newValue } }
  public var fillGeo: [PathRef]? { @inline(__always) get { shapePart?.v.fillGeo } set { if newValue == nil, shapePart == nil { return }; shapePart.own().v.fillGeo = newValue } }
  public var strokeGeo: [PathRef]? { @inline(__always) get { shapePart?.v.strokeGeo } set { if newValue == nil, shapePart == nil { return }; shapePart.own().v.strokeGeo = newValue } }
  /// Set on outlines stored at another size.
  public var geoScale: CGFloat? { @inline(__always) get { shapePart?.v.geoScale } set { if newValue == nil, shapePart == nil { return }; shapePart.own().v.geoScale = newValue } }
  public var symbol: GUID? { @inline(__always) get { copyPart?.v.symbol } set { if newValue == nil, copyPart == nil { return }; copyPart.own().v.symbol = newValue } }
  public var swapped: GUID? { @inline(__always) get { copyPart?.v.swapped } set { if newValue == nil, copyPart == nil { return }; copyPart.own().v.swapped = newValue } }
  public var overrides: RawList? { @inline(__always) get { copyPart?.v.overrides } set { if newValue == nil, copyPart == nil { return }; copyPart.own().v.overrides = newValue } }
  public var derived: RawList? { @inline(__always) get { copyPart?.v.derived } set { if newValue == nil, copyPart == nil { return }; copyPart.own().v.derived = newValue } }
  public var path: [GUID]? { @inline(__always) get { copyPart?.v.path } set { if newValue == nil, copyPart == nil { return }; copyPart.own().v.path = newValue } }
  public var overrideKey: GUID? { @inline(__always) get { copyPart?.v.overrideKey } set { if newValue == nil, copyPart == nil { return }; copyPart.own().v.overrideKey = newValue } }
  public var styleID: Int? { @inline(__always) get { copyPart?.v.styleID } set { if newValue == nil, copyPart == nil { return }; copyPart.own().v.styleID = newValue } }
  public var background: [CGFloat]? { @inline(__always) get { copyPart?.v.background } set { if newValue == nil, copyPart == nil { return }; copyPart.own().v.background = newValue } }
  public var copies: [Copies]? { @inline(__always) get { copyPart?.v.copies } set { if newValue == nil, copyPart == nil { return }; copyPart.own().v.copies = newValue } }
  /// How much larger an instance shows its component.
  /// In a change of an instance: a variable decides the size, so it counts as it stands, see `sized`.
  var sizeStands: Bool { get { copyPart?.v.sizeStands ?? false } set { if !newValue, copyPart == nil { return }; copyPart.own().v.sizeStands = newValue } }
  /// With that: the size that is written beside the variable, which is what the layer was put in order for.
  var sizeSaid: CGSize? { get { copyPart?.v.sizeSaid } set { if newValue == nil, copyPart == nil { return }; copyPart.own().v.sizeSaid = newValue } }
  /// The point it is turned about, as a share of its width and height. nil is its middle.
  public var turnsAbout: CGPoint? { get { copyPart?.v.turnsAbout } set { if newValue == nil, copyPart == nil { return }; copyPart.own().v.turnsAbout = newValue } }
  public var factor: CGFloat? { @inline(__always) get { copyPart?.v.factor } set { if newValue == nil, copyPart == nil { return }; copyPart.own().v.factor = newValue } }
  public var assigns: [GUID: PropValue]? { @inline(__always) get { copyPart?.v.assigns } set { if newValue == nil, copyPart == nil { return }; copyPart.own().v.assigns = newValue } }
  public var refs: [PropRef]? { @inline(__always) get { copyPart?.v.refs } set { if newValue == nil, copyPart == nil { return }; copyPart.own().v.refs = newValue } }
  public var defs: [GUID: PropValue]? { @inline(__always) get { copyPart?.v.defs } set { if newValue == nil, copyPart == nil { return }; copyPart.own().v.defs = newValue } }
  private var vars: Shared<VarPart>? { @inline(__always) get { copyPart?.v.vars } set { if newValue == nil, copyPart == nil { return }; copyPart.own().v.vars = newValue } }
  private mutating func vary(_ f: (inout VarPart) -> Void) { var v = vars?.v ?? VarPart(); f(&v); vars = Shared(v) }
  /// Stand in what a copy says for "nothing", where its component has a mode or a variable.
  static let noMode: GUID = 0, noVariable: GUID = 0
  public internal(set) var modes: [GUID: GUID]? { get { guard let m = vars?.v.modes else { return nil }; guard m.values.contains(Self.noMode) else { return m }; let l = m.filter { $0.value != Self.noMode }; return l.isEmpty ? nil : l } set { if newValue == nil, vars == nil { return }; vary { $0.modes = newValue } } }
  /// How much larger than its variable says the width or the height of a scaled copy is.
  var times: [UInt8: CGFloat]? { get { vars?.v.times } set { if newValue == nil, vars == nil { return }; vary { $0.times = newValue } } }
  /// With the sets for which it says that none of the component's modes counts.
  var saidModes: [GUID: GUID]? { get { vars?.v.modes } set { modes = newValue } }
  var binds: [UInt8: GUID]? { get { vars?.v.binds } set { if newValue == nil, vars == nil { return }; vary { $0.binds = newValue } } }
  var textStyle: GUID? { get { vars?.v.textStyle } set { if newValue == nil, vars == nil { return }; vary { $0.textStyle = newValue } } }
  var words: [UInt8: Modes.Value]? { get { vars?.v.words } set { if newValue == nil, vars == nil { return }; vary { $0.words = newValue } } }
  var moved: Bool { get { vars?.v.moved ?? false } set { if !newValue, vars == nil { return }; vary { $0.moved = newValue } } }
  var sizeWas: CGSize? { get { vars?.v.sizeWas } set { if newValue == nil, vars == nil { return }; vary { $0.sizeWas = newValue } } }
  var follows: [VariantLink]? { get { vars?.v.follows } set { if newValue == nil, vars == nil { return }; vary { $0.follows = newValue } } }
  var agreed: Bool { get { vars?.v.agreed ?? false } set { if !newValue, vars == nil { return }; vary { $0.agreed = newValue } } }
  var stood: GUID? { get { vars?.v.stood } set { if newValue == nil, vars == nil { return }; vary { $0.stood = newValue } } }
  /// A value of its own takes the place of a variable, unless it comes with one.
  private mutating func rebind(_ o: PropsData) {
    if o.follows != nil || o.swapped != nil { follows = o.follows }; if times != nil, let l = o.binds { for k in [12, 13] as [UInt8] where l[k] != nil { times?[k] = o.times?[k] } } else if let t = o.times { times = t }
    let new = o.binds; guard var b = binds else { if let new { binds = new }; if let t = o.textStyle { textStyle = t }; return }
    func own(_ yes: Bool, _ l: UInt8...) { if yes { for k in l { b[k] = nil } } }
    own(o.radii != nil, 1, 14, 15, 16, 17); own(o.opacity != nil, 31); own(o.visible != nil, 10); own(o.strokeWeight != nil, 4); own(o.sides != nil, 18, 19, 20, 21); own(o.gap != nil, 5); own(o.text != nil, 11); own(o.font != nil, 28, 29); own(o.fontSize != nil, 32)
    if let f = o.flow { own(f.pads[0] != nil, 6); own(f.pads[1] != nil, 7); own(f.pads[2] != nil, 8); own(f.pads[3] != nil, 9); own(f.crossGap != nil, 23); own(f.least != nil, 24, 26); own(f.most != nil, 25, 27) }
    binds = b.merging(new ?? [:]) { $1 }; if let t = o.textStyle { textStyle = t }
  }
  mutating func merge(_ o: PropsData) {
    if copyPart?.v.vars != nil || o.copyPart?.v.vars != nil { rebind(o); if let m = o.vars?.v.modes { modes = (saidModes ?? [:]).merging(m) { $1 } } }
    if let p = o.wordPart { if wordPart == nil { wordPart = p } else if wordPart !== p { wordPart.own().v.merge(p.v) } }
    if let p = o.linePart { if linePart == nil { linePart = p } else if linePart !== p { linePart.own().v.merge(p.v) } }
    if let p = o.seatPart { if seatPart == nil { seatPart = p } else if seatPart !== p { seatPart.own().v.merge(p.v) } }
    if let p = o.shapePart {
      if let v = p.v.fillGeo { let s = shapePart.own(); s.v.fillGeo = v; s.v.geoScale = p.v.geoScale }
      // A line has no other outline than this one, so how large it is meant goes with it.
      if let v = p.v.strokeGeo { let s = shapePart.own(); s.v.strokeGeo = v; if s.v.fillGeo?.isEmpty != false { s.v.geoScale = p.v.geoScale } } }
    if let p = o.copyPart {
      if let v = p.v.factor { factor = v }
      if p.v.sizeStands { sizeStands = true; sizeSaid = p.v.sizeSaid }
      if let v = p.v.swapped { swapped = v }
      if let a = p.v.assigns { assigns = (assigns ?? [:]).merging(a) { $1 } } }
    if let v = o.absolute { absolute = v }
    // A copy can change two corners and leave the others to its component.
    if let v = o.radii { if v.contains(where: \.isNaN) { var r = radii ?? (type == nil ? [.nan, .nan, .nan, .nan] : [0, 0, 0, 0]); for i in v.indices where !v[i].isNaN { r[i] = v[i] }; radii = r } else { radii = v } }
    if let v = o.strokeWeight { strokeWeight = v }
    if let v = o.name { name = v }
    if let v = o.visible { visible = v }
    if let v = o.opacity { opacity = v }
    if let v = o.blend { blend = v }
    if let v = o.size { size = v }
    if let v = o.transform { transform = v }
    if let v = o.fills { fills = v }
    if let v = o.strokes { strokes = v }
    if let v = o.effects { effects = v }
    if let v = o.noClip { noClip = v }
    if let v = o.mask { mask = v }; if let v = o.pinned { pinned = v }
    if o.fills != nil && o.fillStyle == nil { fillStyle = nil } else if let v = o.fillStyle { fillStyle = v }
    if o.strokes != nil && o.strokeStyle == nil { strokeStyle = nil } else if let v = o.strokeStyle { strokeStyle = v }
  }
}
public final class Node {
  public var p: Props; public internal(set) var index: Int
  /// In a slot that a copy filled itself: the record that holds the layers. -1 for all others.
  var slotted = -1
  public internal(set) weak var parent: Node?
  /// Layers inside a component instance are shared, so they are view-only for now.
  public internal(set) var insideInstance = false
  /// Contents are built on first use, so off-screen and tiny layers cost almost nothing.
  /// Looks for its file each time: a layer kept after its file was closed has nothing in it, instead of ending the app.
  var loader: (count: Int, make: (Int) throws -> Node)?
  private var built: [Node] = []
  public internal(set) var hasChildren = false
  public var loaded: Bool { isCopy ? opened : loader == nil }
  /// For copies made to draw from, see Stores: the layer this is a copy of, and whether the contents are filled in.
  weak var live: Node?; public let isCopy: Bool, serial: UInt64; private var filled = false
  /// The latest copy of this layer. Only used while holding the document.
  var copy: Node?
  var opened: Bool { Latch.with(serial) { filled } }
  /// For copies: where each layer in here can paint, in the order they are painted. nil when there are masks.
  private var spots: [Whereabouts]?
  /// The contents of a copy and where they paint, taken in one go: another thread may be filling this copy right now.
  var placed: (kids: [Node], spots: [Whereabouts])? { Latch.with(serial) { filled ? spots.map { (built, $0) } : nil } }
  func fill(_ v: [Node], _ e: CGRect) { let s = Whereabouts.all(v, stacked(v)); Latch.with(serial) { if !filled { built = v; spots = s; cachedExtent = e; filled = true } } }
  init(copyOf n: Node) { p = n.p; index = n.index; slotted = n.slotted; insideInstance = n.insideInstance; hasChildren = n.hasChildren; stamp = n.stamp; serial = n.serial; isCopy = true; live = n; cachedExtent = n.extent }
  public var children: [Node] {
    get { if isCopy { return Latch.with(serial) { built } }; if let l = loader { adopt((try? (0..<l.count).map(l.make)) ?? []) }; return built }
    set { adopt(newValue); dirty() }
  }
  private func adopt(_ v: [Node]) { for c in v { c.parent = self }; Self.door.lock(); let old = built; loader = nil; built = v; hasChildren = !v.isEmpty; Self.door.unlock(); withExtendedLifetime(old) {}; forgetExtents() }
  /// Lets go of contents that can be built again. How the layer looks stays the same, and so does the room it takes. Only while holding the document.
  func fold(_ l: (count: Int, make: (Int) throws -> Node)) -> [Node] { Self.door.lock(); let old = built; built = []; loader = l; copy = nil; Self.door.unlock(); return old }
  /// Held only while the contents of a layer are put in place or looked up, so nobody waits for it.
  private static let door = NSLock()
  /// The contents if they are there already, nil if they still have to be built. For the main thread, which makes every change to layers itself:
  /// it can look at them while another thread draws. Everyone else needs the document to themselves.
  public var ready: [Node]? { Self.door.lock(); defer { Self.door.unlock() }; return loader == nil ? built : nil }
  /// Goes up whenever this layer or anything inside it changes, so blurred pictures of it can be kept until then.
  private(set) var stamp = 0
  public var changes: Int { stamp }
  /// Builds the contents one layer at a time, calling `pause` in between. Another thread may load or edit this layer during a
  /// pause, so the result is only kept if nobody else has loaded it. False means `pause` asked to stop.
  func load(pause: () -> Bool) -> Bool {
    guard let l = loader else { return true }; let then = stamp
    var made: [Node] = []; made.reserveCapacity(l.count)
    for i in 0..<l.count {
      guard let n = try? l.make(i) else { made = []; break }
      made.append(n); if !pause() { return false }
    }
    // A copy that was changed meanwhile has new contents to build.
    if !loaded { if stamp != then { return load(pause: pause) }; adopt(made) }
    return true
  }
  var cachedExtent: CGRect?
  var tally: Tally?
  /// A page can hold hundreds of thousands of layers. Letting go of them takes a moment, which nobody should have to wait for.
  deinit { tally?.add(-1); if p.type == "CANVAS", !built.isEmpty { Leftovers.drop(built) } }
  init(_ p: Props, _ i: Int) { self.p = p; index = i; isCopy = false; serial = Serial.next() }
  /// Something with a name and a place in the list of layers that no record stands for yet.
  static func unwritten(_ type: String, _ name: String, in p: Node) -> Node { var q = Props(); q.type = type; q.name = name; let n = Node(q, -1); n.parent = p; return n }
  public var clips: Bool { p.type != "CANVAS" && hasChildren && p.noClip != true && p.resizeToFit != true && p.type != "SECTION" && p.type != "BOOLEAN_OPERATION" }
  private var base: CGRect {
    let edge = max(32, (p.strokeWeight ?? 0) * (p.type == "LINE" || isWords ? 6 : 2))
    var r = CGRect(origin: .zero, size: p.size ?? .zero).insetBy(dx: -edge, dy: -edge); if isWords, let l = p.decorations { for d in l { for q in d.rects { r = r.union(q.insetBy(dx: -2, dy: -q.height * 2 - 2)) } } }
    // On a path the letters stand on the line, which can be the edge of the box itself.
    if isPathText { for g in p.glyphs ?? [] { r = r.union(CGRect(origin: g.position, size: .zero).insetBy(dx: -g.size * 1.5, dy: -g.size * 1.5)) } }
    let out = hangs; if out > 0 { r.origin.x -= out; r.size.width += out }
    if let list = p.copies { let s = r; for t in Copies.all(list, p.size ?? .zero) { r = r.union(s.applying(t)) } }
    return r
  }
  /// Shadows and blurs also spread whatever the contents paint outside the box.
  private func spread(_ r: CGRect) -> CGRect { var r = r; for e in p.effects ?? [] where e.visible && e.type != 3 { let d = e.reach; r = r.insetBy(dx: -d, dy: -d) }; return r }
  /// What this layer can paint without its contents. Unlike `extent` it never depends on what has been read so far.
  var ownExtent: CGRect { spread(base) }
  /// Everything this layer can paint, in its own coordinates.
  public var extent: CGRect {
    if isCopy { return Latch.with(serial) { cachedExtent ?? .zero } }
    if let e = cachedExtent { return e }
    var r = base
    if !loaded {   // unknown contents may overflow: be generous, and do not remember the guess
      if !clips { r = r.insetBy(dx: -r.width / 2 - 200, dy: -r.height / 2 - 200) }
      return spread(r)
    }
    if !clips { for c in children where c.p.visible != false { r = r.union(c.extent.applying(c.p.transform ?? .identity)) } }
    if let list = p.copies { let s = r; for t in Copies.all(list, p.size ?? .zero) { r = r.union(s.applying(t)) } }
    r = spread(r); cachedExtent = r; return r
  }
  private func forgetExtents() { var n: Node? = self; while let k = n { k.cachedExtent = nil; n = k.parent } }
  /// Notes a change here only. The layers around it have to be told as well.
  func touch() { stamp &+= 1 }
  public func dirty() { forgetExtents(); var n: Node? = self; while let k = n { k.stamp &+= 1; n = k.parent } }
  /// Contents from the bottom up. A frame with auto layout can have its first layer on top; layers placed by hand in it keep their turn.
  public func stacked(_ l: [Node]) -> [Node] {
    guard p.flow?.reversed == true, p.stack == 1 || p.stack == 2, l.count > 1, !l.contains(where: { $0.p.mask == true && $0.p.visible != false }) else { return l }
    var turn = l.filter { $0.p.absolute != true }[...]; return l.map { $0.p.absolute == true ? $0 : turn.removeLast() } }
  public var toPage: CGAffineTransform {
    var t = p.transform ?? .identity, n = parent
    while let k = n { if let u = k.p.transform { t = t.concatenating(u) }; n = k.parent }
    return t
  }
  public var pageFrame: CGRect { CGRect(origin: .zero, size: p.size ?? .zero).applying(toPage) }
}

extension Reader {
  mutating func float() throws -> CGFloat {
    let b0 = try byte(); if b0 == 0 { return 0 }
    let v = UInt32(b0) | UInt32(try byte()) << 8 | UInt32(try byte()) << 16 | UInt32(try byte()) << 24
    let f = Float(bitPattern: v << 23 | v >> 9); return abs(f) < 1e12 ? CGFloat(f) : 0      // damage: endless, not a number, or far outside any design
  }
  mutating func bool() throws -> Bool { try byte() != 0 }
  mutating func guid() throws -> GUID { let s = try varuint(); return UInt64(s & 0xffffffff) << 32 | UInt64(try varuint() & 0xffffffff) }
  mutating func point() throws -> CGPoint { let x = try float(); return CGPoint(x: x, y: try float()) }
  mutating func color() throws -> [CGFloat] { [try float(), try float(), try float(), try float()] }
  mutating func matrix() throws -> CGAffineTransform {
    let a = try float(), c = try float(), x = try float(), b = try float(), d = try float(), y = try float()
    return CGAffineTransform(a: a, b: b, c: c, d: d, tx: x, ty: y)
  }
  @inline(__always) mutating func list<T>(_ f: (inout Reader) throws -> T) throws -> [T] {
    let n = try varuint(); var o: [T] = []; o.reserveCapacity(min(n, count - pos, 4096))
    for _ in 0..<n { o.append(try f(&self)) }; return o
  }
  /// Lower-case hex of a byte list, as used for image names.
  mutating func hex() throws -> String {
    let n = try varuint(); guard n <= count - pos else { throw FigError.truncated }
    let digits = Array("0123456789abcdef".utf8); var o: [UInt8] = []; o.reserveCapacity(n * 2)
    for _ in 0..<n { let b = Int(try byte()); o.append(digits[b >> 4]); o.append(digits[b & 15]) }
    return String(decoding: o, as: UTF8.self)
  }
}

/// Document tree. Only guid/type/name/parent are read on open; nodes are decoded when a page is shown.
public final class Scene {
  public let doc: FigDocument
  public struct Head { public var guid: GUID = 0, parent: GUID = 0, order = "", type = 0, name = "" }
  /// One entry per node. Names are read from the message when asked for, not stored.
  public struct Heads: RandomAccessCollection {
    let doc: FigDocument, more: [Head], moved: [Int: String], parents: [Int: GUID], types: [Int: Int]
    public var startIndex: Int { 0 }
    public var endIndex: Int { doc.columns.guid.count + more.count }
    public subscript(i: Int) -> Head {
      let c = doc.columns, n = c.guid.count
      if i >= n { return more[i - n] }
      return Head(guid: c.guid[i], parent: parents[i] ?? c.parent[i], order: moved[i] ?? doc.text(at: c.order[i]), type: types[i] ?? Int(c.type[i]), name: doc.text(at: c.name[i]))
    }
  }
  public var heads: Heads { Heads(doc: doc, more: newHeads, moved: newOrder, parents: newParent, types: newType) }
  /// Layers added, and positions changed, since opening. The lists read from the file stay as they are.
  private(set) var newParent: [Int: GUID] = [:]
  /// Frames that became components, by place in the file.
  private(set) var newType: [Int: Int] = [:]
  private var newHeads: [Head] = [], newOrder: [Int: String] = [:]
  var byGUID: GUIDMap, kids: Children
  var cache: [Int: Props] = [:]
  var brushes: [GUID: Rough.Brush] = [:]
  let centres = CentredLines(), letterLines = LetterLines()
  let typeNames: [Int: String], propFields: [Int: String]
  private let plan: Plan, defs: [Int]
  /// What is being read is a change in a copy, which says nothing about what it leaves out.
  var partly = false
  /// The record or change read last had links to variables.
  var sawLinks = false
  var sheetAt: Int?, profileKnown: (edit: Data?, value: ColorProfile?)?
  /// A paint with a GIF was read. The player looks for them only then.
  public internal(set) var hasGifs = false
  /// Variables and styles that have a key, as those from a library do.
  /// Keys that several records have, see `keyed`.
  var twins: [String: [(version: String, id: GUID)]] = [:]
  var varKeys: [String: GUID] = [:], varCache: [GUID: [CGFloat]] = [:]
  var tables: [Int: (over: Table, derived: Table)] = [:]
  /// Variables with more than one value, such as light and dark.
  public private(set) lazy var modes = Modes(self)
  /// The page on screen, whose copies must follow a component that changes on another page.
  public weak var shown: Node?
  /// Which copy each filled slot seen so far belongs to.
  var holders: [GUID: Int] = [:]
  /// Off while a change puts the contents of copies in order itself. It starts from what is stored.
  var fitsBare = true
  /// Whether the window is using layers inside a copy, so that they have to stay the same objects. Without an answer they stay.
  public var held: ((Node) -> Bool)?
  /// Copies drawn anew since somebody last asked, with where they were and are.
  public var renewed: [Renewed] = []
  /// Doesn't keep the page: replacing builds pages of its own, and everything in them would stay until the window asks. After a few rounds
  /// there were too many layers, and copies could no longer be built.
  public struct Renewed { public private(set) weak var root: Node?; public var rect: CGRect; init(_ n: Node, _ r: CGRect) { root = n; rect = r } }
  /// The part of the page in view. With it, a change with very many copies does those first and leaves the others to `catchUp`.
  public var near: (() -> CGRect)?
  public internal(set) var waiting: [Node] = []
  var copiesInFile: [GUID: [Int]]?
  var reshaped: [Int: (words: Bool, shape: Bool)] = [:]
  public internal(set) var pages: [Int] = []
  /// The pages are not those of the file that was opened, so a place in it can't be told by number.
  public var pagesMoved: Bool { pages != opened }
  private var opened: [Int] = []
  /// Every step that is still held somewhere, so all of them can let go of layers at once.
  let steps = NSHashTable<Step>.weakObjects()
  /// Takes note of everything that changes while `recorded` runs.
  var recorder: Step?
  let styles = StyleShelf()
  /// Layers that exist now. The largest page we know has about 100,000; a damaged file can ask for endless ones.
  public var made: Int { tally.value }; let tally = Tally(); static let most = 400_000
  /// Which ids here stand for ones in other files that layers were pasted from.
  let id = UUID(); var carried: [UUID: [GUID: GUID]] = [:]; /// While something is pasted: which layers in slots were copied for a copy of their own.
  var twinned: [(new: GUID, of: GUID)]?
  var nextSession: UInt64 = 0, nextLocal: UInt64 = 0
  /// Letter outlines added since opening: font and glyph -> number.
  /// Numbers of the outlines of letters added so far, by font and letter.
  var outlineNumbers: [Int: Int] = [:], letterFonts: [ObjectIdentifier: LetterFont] = [:], letterNames: [String: Int] = [:]
  /// Set while one piece of work goes through many texts.
  var shelf: Shelf?
  /// The part of the page that is seen, while a change is only being tried. Letters of texts in instances outside it stay as they are then: the change is taken back before anything is kept.
  public var glance: CGRect?
  /// Those texts, with what they will look like. They get their letters when the view moves there.
  var lettersLeft: [(node: Node, model: TextModel)] = []
  /// What the last step that arranged texts used of it.
  var shelfBefore: Shelf?
  private(set) lazy var letterFields = LetterFields(doc.schema)
  var lineBlobs: [Data: Int] = [:], making: Step?, trials: [Int] = []
  func appendHead(_ h: Head) { newHeads.append(h) }
  /// Records of the file that stand somewhere else than they did, or are of another type.
  var movedHeads: Set<Int> { Set(newParent.keys).union(newOrder.keys).union(newType.keys) }
  func setHeadOrder(_ i: Int, _ o: String) { let n = doc.columns.guid.count; if i >= n { newHeads[i - n].order = o } else { newOrder[i] = o } }

  func setHeadType(_ i: Int, _ t: Int) { let n = doc.columns.guid.count; if i >= n { newHeads[i - n].type = t } else { newType[i] = t == Int(doc.columns.type[i]) ? nil : t } }
  func setHeadParent(_ i: Int, _ g: GUID) { let n = doc.columns.guid.count; if i >= n { newHeads[i - n].parent = g } else { newParent[i] = g } }

  public init(_ d: FigDocument) throws {
    doc = d
    typeNames = Dictionary(d.schema.defs[d.schema.index["NodeType"]!].fields.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
    propFields = Dictionary((d.schema.index["ComponentPropNodeField"].map { d.schema.defs[$0].fields } ?? []).map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
    plan = d.schema.plan
    defs = D.allCases.map { (try? d.schema.plan.def($0)) ?? -1 }
    var again: [String: [GUID]] = [:]; for k in d.columns.keys { let t = d.text(at: k.at), g = d.columns.guid[Int(k.node)]; if let was = varKeys.updateValue(g, forKey: t) { again[t, default: [was]].append(g) } }
    let t = d.takeTree(); byGUID = t.map; kids = Children(d, t.map, t.tree); Trace.mark("children")
    twins = again.mapValues { l in l.compactMap { g in byGUID[g].flatMap { try? own($0)["version"] }.flatMap { v in try? read(v) { try $0.string() } }.map { ($0, g) } } }
    let canvas = Set(typeNames.filter { $0.value == "CANVAS" }.map { Int32(truncatingIfNeeded: $0.key) }), one = canvas.count == 1 ? canvas.first : nil
    let found = try d.columns.type.indices.filter { let t = d.columns.type[$0]; return try (one.map { $0 == t } ?? canvas.contains(t)) && load($0).visible != false }
    pages = kids.ordered(found); opened = pages
    Trace.mark("pages"); modes.start()
  }

  /// The same layers once more, for work this scene must not hear of. Nothing is read again, and what is remembered of layers doesn't come along.
  init(beside s: Scene) {
    doc = FigDocument(beside: s.doc); typeNames = s.typeNames; propFields = s.propFields; plan = s.plan; defs = s.defs; byGUID = s.byGUID; kids = s.kids; varKeys = s.varKeys; twins = s.twins; pages = s.pages; opened = s.opened; holders = s.holders; nextSession = s.nextSession; nextLocal = s.nextLocal
    newParent = s.newParent; newType = s.newType; newHeads = s.newHeads; newOrder = s.newOrder }

  @inline(__always) func each(_ def: D, _ r: inout Reader, _ body: (F, inout Reader) throws -> Void) throws {
    let di = defs[def.rawValue]
    guard di >= 0 else { throw FigError.badSchema("\(def)") }
    while true {
      let id = try r.varuint(); if id == 0 { return }
      let op = try plan.op(di, id)
      if op.tag == .none { try r.skip(plan, op); continue }
      let start = r.pos; try body(op.tag, &r); if r.pos == start { try r.skip(plan, op) }
    }
  }
  func node(_ i: Int, _ body: (F, inout Reader) throws -> Void) throws {
    try doc.message.withUnsafeBytes { raw in
      let at = doc.nodes[i]; var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: at.upperBound, pos: at.lowerBound)
      try each(.NodeChange, &r, body) }
  }
  func paint(_ r: inout Reader) throws -> Paint {
    var p = Paint(); func woven() -> Pattern { if let w = p.pattern { return w }; let w = Pattern(); p.pattern = w; return w }; var gap: CGPoint?, moving: String?, frame = 0
    try each(.Paint, &r) { n, r in switch n {
      case .type: p.type = try r.varuint()
      case .color: p.color = try r.color()
      case .opacity: p.opacity = try r.float()
      case .visible: p.visible = try r.bool()
      case .blendMode: p.blend = try r.varuint()
      case .colorVar: p.colorVar = try self.alias(&r).alias
      case .stopsVar: p.stopVars = try self.stopVars(&r)
      case .stops: p.stops = try r.list { (try $0.color(), try $0.float()) }
      case .transform: p.transform = try r.matrix()
      case .imageScaleMode: p.scaleMode = try r.varuint()
      case .scale: p.scale = try r.float()
      case .originalImageWidth: p.imageWidth = CGFloat(try r.varuint())
      case .paintFilter: p.adjust = try self.adjustments(&r)
      case .sourceNodeId: woven().source = try r.guid()
      case .spacing: let v = try r.float(); woven().gap = CGPoint(x: v, y: v)      // older files have one gap for both ways
      case .patternSpacing: gap = try r.point()
      case .patternTileType: woven().kind = try r.varuint()
      case .horizontalAlignment: woven().across = try r.varuint()
      case .verticalAlignment: woven().down = try r.varuint()
      case .image: try each(.Image, &r) { n, r in if n == .hash { p.image = try r.hex() } }
      case .animatedImage: try each(.Image, &r) { n, r in if n == .hash { moving = try r.hex() } }
      case .animationFrame: frame = try r.varuint()
      default: break } }
    if let moving, !moving.isEmpty { p.gif = Gif(moving, frame); hasGifs = true }
    if p.type != 8 { p.pattern = nil } else if let gap { woven().gap = gap }
    if let g = p.colorVar, let v = variable(g), !modes.repaint(&p, g, v) {
      // The layer keeps its own opacity, unless its stored colour is from before the variable became see-through.
      let old = zip(v.prefix(3), p.color).contains { abs($0 - $1) > 0.004 } && p.opacity == 1 && p.color[3] == 1
      p.color = [v[0], v[1], v[2], old ? v[3] : p.color[3]]
    }
    return p
  }
  /// Reads a VariableData: either a link to another variable or a literal colour.
  func alias(_ r: inout Reader) throws -> (alias: GUID?, color: [CGFloat]?) {
    var out: (alias: GUID?, color: [CGFloat]?) = (nil, nil)
    try each(.VariableData, &r) { n, r in if n == .value { try self.each(.VariableAnyValue, &r) { n, r in
      if n == .colorValue { out.color = try r.color() }
      if n == .alias { try self.each(.VariableID, &r) { n, r in
        if n == .guid { out.alias = try r.guid() }
        if n == .assetRef { out.alias = try self.asset(&r) } } } } } }
    return out
  }
  /// The variable or the style a link into a library means. A file can hold two versions of one, both with the same key, for components that were taken from the library at different times.
  /// Each link names its version, and that is always one of a record (504,250 of 504,250 links in real files whose key is there).
  func keyed(_ key: String, _ version: @autoclosure () -> String?) -> GUID? {
    guard !twins.isEmpty, let l = twins[key], let v = version(), let t = l.first(where: { $0.version == v }) else { return varKeys[key] }; return t.id }
  func asset(_ r: inout Reader) throws -> GUID? {
    let at = r.pos; var k: String?; try each(.AssetRef, &r) { n, r in if n == .key { k = try r.string() } }; guard let k else { return nil }
    return keyed(k, version(Data(bytes: r.base + at, count: r.pos - at))) }
  func version(_ asset: Data?) -> String? { asset.flatMap { try? fields("AssetRef", $0)["version"] }.flatMap { v in try? read(v) { try $0.string() } } }
  /// The same for a link that was read as a dictionary.
  func keyed(_ asset: Any?) -> GUID? { guard let a = asset as? [String: Any], let k = a["key"] as? String else { return nil }; return keyed(k, a["version"] as? String) }
  /// Follows a colour variable to its literal value in the collection's default mode.
  public func variable(_ g: GUID, _ depth: Int = 0) -> [CGFloat]? {
    if let c = varCache[g] { return c }
    guard depth < 16, let i = byGUID[g] else { return nil }
    if !modes.edited.isEmpty || byGUID[g].map({ doc.edits[$0] != nil }) == true { guard case .color(let c)? = modes.plain(g) else { return nil }; varCache[g] = c; return c }
    var set: GUID?, values: [(GUID, GUID?, [CGFloat]?)] = [], result: [CGFloat]?
    try? node(i) { f, r in
      if f == .variableSetID { try self.each(.VariableSetID, &r) { n, r in if n == .guid { set = try r.guid() } } }
      if f == .variableDataValues { try self.each(.VariableDataValues, &r) { n, r in if n == .entries { _ = try r.list { r in
        var m: GUID = 0, v: (alias: GUID?, color: [CGFloat]?) = (nil, nil)
        try self.each(.VariableDataValuesEntry, &r) { n, r in if n == .modeID { m = try r.guid() } else if n == .variableData { v = try self.alias(&r) } }
        values.append((m, v.alias, v.color)) } } } }
    }
    var modes: [(GUID, String)] = []
    if let s = set, let si = byGUID[s] { try? node(si) { f, r in if f == .variableSetModes { _ = try r.list { r in
      var id: GUID = 0, o = ""
      try self.each(.VariableSetMode, &r) { n, r in if n == .id { id = try r.guid() } else if n == .sortPosition { o = try r.string() } }
      modes.append((id, o)) } } } }
    let first = modes.min { $0.1.utf8.lexicographicallyPrecedes($1.1.utf8) }?.0
    if let v = values.first(where: { $0.0 == first }) ?? values.first { result = v.2 ?? v.1.flatMap { variable($0, depth + 1) }; if v.1 == nil, v.2 == nil, case .color(let c)? = self.modes.plain(g) { result = c } }
    if let c = result { varCache[g] = c }
    return result
  }
  func effect(_ r: inout Reader) throws -> Effect {
    var e = Effect()
    try each(.Effect, &r) { n, r in switch n {
      case .type: e.type = try r.varuint(); case .color: e.color = try r.color(); case .offset: e.offset = try r.point()
      case .radius: e.radius = try r.float(); case .visible: e.visible = try r.bool()
      case .blendMode: e.blend = max(try r.varuint(), 1)
      case .colorVar: if let g = try self.alias(&r).alias { e.vars = (e.vars ?? []) + [(10, g)] }
      case .spread: e.spread = try r.float(); case .showShadowBehindNode: e.behind = try r.bool()
      case _ where EffectNumber.of(n) != nil: if let q = EffectNumber.of(n), let g = try self.alias(&r).alias { e.vars = (e.vars ?? []) + [(q.rawValue, g)] }
      default: try self.extra(n, &r, &e) } }
    return e
  }
  func geo(_ r: inout Reader) throws -> [PathRef] { try r.list { r in
    var p = PathRef()
    try self.each(.Path, &r) { n, r in if n == .commandsBlob { p.blob = try r.varuint() } else if n == .windingRule { p.evenOdd = try r.varuint() == 1 } else if n == .styleID { p.style = UInt32(truncatingIfNeeded: try r.varuint()) } }
    return p } }
  func glyphs(_ def: D, _ r: inout Reader, lines: (([Decoration]) -> Void)? = nil) throws -> [Glyph]? {
    var out: [Glyph]?, cut = -1
    try each(def, &r) { n, r in if n == .truncationStartIndex { let v = try r.varuint(); cut = v >> 1 ^ -(v & 1) } else if n == .decorations, let lines { lines(try self.decorations(&r)) } else if n == .glyphs { out = try r.list { r in
      var g = Glyph()
      try self.each(.Glyph, &r) { n, r in switch n {
        case .commandsBlob: g.blob = try r.varuint(); case .position: g.position = try r.point(); case .fontSize: g.size = try r.float()
        case .firstCharacter: g.char = try r.varuint(); case .styleID: g.style = try r.varuint(); case .rotation: g.rotation = try r.float(); case .emojiCodePoints: g.emoji = try r.list { try $0.varuint() }; default: break } }
      return g } } }
    // Shortened text keeps every letter. The dots, which point back at character 0, stand just before the hidden ones.
    if cut >= 0, let g = out { if cut > 1, cut <= g.count, g[cut - 1].char == 0 { out = Array(g[..<cut]) } else if let dots = g.indices.dropFirst().first(where: { g[$0].char == 0 }) { out = Array(g[...dots]) } else { out = g.filter { $0.char < cut } } }
    return out
  }
  /// The fills that regions of a vector have of their own. Most entries only say something about points.
  func regionFills(_ r: inout Reader, _ src: Data?, _ p: inout PropsData) throws {
    try each(.VectorData, &r) { n, r in guard n == .styleOverrideTable else { return }; var t: [Int: [Paint]] = [:]
      for s in try r.list({ try self.props(&$0, src) }) { if let id = s.styleID, let f = self.styled(s.fillStyle) ?? s.fills { t[id] = f } }; if !t.isEmpty { p.styleTable = t } }
  }
  func textData(_ r: inout Reader, _ src: Data?, _ p: inout PropsData) throws {
    try each(.TextData, &r) { n, r in switch n {
      case .characters: p.text = try r.string()
      case .characterStyleIDs: p.charStyles = try r.list { try $0.varuint() }
      case .styleOverrideTable:
        var t: [Int: [Paint]] = [:], u: [Int: LineLook] = [:]
        for s in try r.list({ try self.props(&$0, src) }) { if let id = s.styleID { if let f = self.styled(s.fillStyle) ?? s.fills { t[id] = f }; if let l = s.lineLook { u[id] = l } } }
        p.styleTable = t; p.lineLooks = u.isEmpty ? nil : u
      default: break } }
  }
  /// The style a link leads to. One that came along from a library is named by its key.
  func style(_ r: inout Reader) throws -> GUID? { var g: GUID?; try each(.StyleId, &r) { n, r in if n == .guid { g = try r.guid() } else if n == .assetRef { g = try self.asset(&r) } }; return g }
  func value(_ r: inout Reader) throws -> PropValue {
    var v = PropValue()
    try each(.ComponentPropValue, &r) { n, r in switch n {
      case .boolValue: v.bool = try r.bool(); case .guidValue: v.guid = try r.guid()
      case .textValue: var p = PropsData(); try self.textData(&r, nil, &p); v.text = p.text
      default: break } }
    return v
  }
  /// `src` owns the bytes when they are not the document's message.
  func props(_ r: inout Reader, _ src: Data?) throws -> Props { var p = PropsData(); try props(&r, src, &p); return Props(p) }
  private func props(_ r: inout Reader, _ src: Data?, _ p: inout PropsData) throws {
    let fields = propFields, unsaid: [CGFloat] = partly ? [.nan, .nan, .nan, .nan] : [0, 0, 0, 0]; var newer: [PropRef] = [], veil: CGFloat = 1, glow: GUID?, lock: Int?
    // Newer files say it here, and then this counts: 1 is the whole layer. 2 is only the background of a section, whose layers stay free.
    defer { if let lock { p.pinned = lock == 1 } }
    // Shadows and blurs that a shared style decides. Often nothing is stored on the layer itself.
    defer { if let g = glow, let i = byGUID[g], let s = try? load(i) { p.effects = s.effects ?? [] } }
    defer { if veil != 1, p.type == "CANVAS" { p.background = Self.veiled(p.background, veil) } }
    defer { if !newer.isEmpty { p.refs = newer + (p.refs ?? []).filter { r in !newer.contains { $0.field == r.field } } } }
    try each(.NodeChange, &r) { n, r in switch n {
      case .guid: p.guid = try r.guid()
      case .type: p.type = self.typeNames[try r.varuint()]; if p.background != nil, p.type != "CANVAS" { p.background = nil }     // records written here name the colour first
      case .name: p.name = try r.string()
      case .visible: p.visible = try r.bool()
      case .opacity: p.opacity = try r.float()
      case .cornerRadius: let v = try r.float(); if p.radii == nil { p.radii = [v, v, v, v] }
      case .rectangleTopLeftCornerRadius: p.radii = p.radii ?? unsaid; p.radii![0] = try r.float()
      case .rectangleTopRightCornerRadius: p.radii = p.radii ?? unsaid; p.radii![1] = try r.float()
      case .rectangleBottomRightCornerRadius: p.radii = p.radii ?? unsaid; p.radii![2] = try r.float()
      case .rectangleBottomLeftCornerRadius: p.radii = p.radii ?? unsaid; p.radii![3] = try r.float()
      case .rectangleCornerRadiiIndependent: p.ownCorners = try r.bool()
      case .strokeWeight: p.strokeWeight = try r.float()
      case .strokeAlign: p.strokeAlign = UInt8(truncatingIfNeeded: try r.varuint())
      case .strokeCap: p.strokeCap = UInt8(truncatingIfNeeded: try r.varuint())
      case .strokeJoin: p.strokeJoin = UInt8(truncatingIfNeeded: try r.varuint())
      case .miterLimit: p.miter = try r.float()
      case .dashPattern: p.dash = try r.list { try $0.float() }
      case .borderStrokeWeightsIndependent: p.sided = try r.bool()
      case .borderTopWeight, .borderRightWeight, .borderBottomWeight, .borderLeftWeight:
        p.sides = p.sides ?? [.nan, .nan, .nan, .nan]; p.sides![Int(n.rawValue - F.borderTopWeight.rawValue)] = try r.float()
      case .cornerSmoothing: p.smoothing = Float(try r.float())
      case .rotationOrigin: p.turnsAbout = try r.point()
      case .maskType: p.maskType = UInt8(truncatingIfNeeded: try r.varuint())
      case .maskIsOutline: p.maskOutline = try r.bool()
      case .backgroundColor: if p.type == "CANVAS" || p.type == nil { p.background = try r.color() }
      case .backgroundOpacity: veil *= try r.float()
      case .backgroundEnabled: if try !r.bool() { veil = 0 }
      case .transformModifiers: p.copies = try self.copies(&r)
      case .dynamicStrokeSettings, .strokeBrushGuid, .strokeSeed, .scatterStrokeSettings, .stretchStrokeSettings, .variableWidthPoints, .pathTrim: try self.rough(n, &r, &p)
      case .arcData: p.arc = try self.arc(&r)
      case .fontName: p.font = [try r.string(), try r.string(), try r.string()]
      case .fontSize: p.fontSize = try r.float()
      case .textDecoration: let v = try r.varuint(); p.lineLook = p.lineLook.map { var l = $0; l.line = v; return l } ?? LineLook(line: v)
      case .textDecorationStyle: let v = try r.varuint(); p.lineLook = p.lineLook.map { var l = $0; l.kind = v; return l } ?? LineLook(kind: v)
      case .textDecorationFillPaints: let v = try r.list { try self.paint(&$0) }; p.lineLook = p.lineLook.map { var l = $0; l.paints = v; return l } ?? LineLook(paints: v)
      case .hangingPunctuation, .hangingList: if try r.bool() { p.hangs = true }
      case .stackMode: p.stack = try r.varuint()
      case .stackSpacing: p.gap = try r.float()
      case .stackPositioning: p.absolute = try r.varuint() == 1
      case .blendMode: p.blend = try r.varuint()
      case .size: let s = try r.point(); p.size = CGSize(width: s.x, height: s.y)
      case .transform: p.transform = try r.matrix()
      case .fillPaints: p.fills = try r.list { try self.paint(&$0) }
      case .strokePaints: p.strokes = try r.list { try self.paint(&$0) }
      case .fillGeometry: p.fillGeo = try self.geo(&r)
      case .strokeGeometry: p.strokeGeo = try self.geo(&r)
      case .effects: p.effects = try r.list { try self.effect(&$0) }
      case .styleIdForEffect: glow = try self.style(&r)
      case .frameMaskDisabled: p.noClip = try r.bool()
      case .resizeToFit: p.resizeToFit = try r.bool()
      case .mask: p.mask = try r.bool()
      case .locked: p.pinned = try r.bool()
      case .lockMode: lock = try r.varuint()
      case .overrideKey: let g = try r.guid(); if g != .max { p.overrideKey = g }     // the largest id stands for none
      case .overriddenSymbolID: let g = try r.guid(); if g != .max { p.swapped = g }
      case .styleID: p.styleID = try r.varuint()
      case .styleIdForFill: p.fillStyle = try self.style(&r)
      case .styleIdForStrokeFill: p.strokeStyle = try self.style(&r)
      case .guidPath: try self.each(.GUIDPath, &r) { n, r in if n == .guids { p.path = try r.list { try $0.guid() } } }
      case .derivedSymbolData: p.derived = try self.raw(&r, src)
      case .symbolData: try self.each(.SymbolData, &r) { n, r in
        if n == .symbolID { p.symbol = try r.guid() } else if n == .symbolOverrides { p.overrides = try self.raw(&r, src) } else if n == .uniformScaleFactor { p.factor = try r.float() } }
      case .parameterConsumptionMap: self.sawLinks = true; let at = r.pos; newer = try self.links(&r); if self.modes.reads { let end = r.pos; r.pos = at; let (b, v, t) = try self.binds(&r); if let t { p.times = t }; if let b { p.binds = (p.binds ?? [:]).merging(b) { $1 } }; if let v { p.follows = v }; r.pos = end }
      case .variableConsumptionMap: self.sawLinks = true; if self.modes.reads { let (b, v, t) = try self.binds(&r); if let t { p.times = t }; if let b { p.binds = b.merging(p.binds ?? [:]) { $1 } }; if let v, p.follows == nil { p.follows = v } }
      case .styleIdForText: if self.modes.reads { p.textStyle = try self.style(&r) }
      case .variableModeBySetMap: if let m = try self.ownModes(&r) { p.modes = m }
      case .textData: try self.textData(&r, src, &p)
      case .vectorData: try self.regionFills(&r, src, &p)
      case .derivedTextData: var lines: [Decoration]?; p.glyphs = try self.glyphs(.DerivedTextData, &r) { lines = $0 }; p.decorations = lines ?? (p.glyphs == nil ? nil : [])
      case .componentPropRefs: p.refs = try r.list { r in
        var c = PropRef()
        try self.each(.ComponentPropRef, &r) { n, r in if n == .defID { c.def = try r.guid() } else if n == .componentPropNodeField { c.field = fields[try r.varuint()] ?? "" } }
        return c }
      case .componentPropAssignments:
        var a: [GUID: PropValue] = [:]
        _ = try r.list { r in
          var id: GUID = 0, v = PropValue()
          try self.each(.ComponentPropAssignment, &r) { n, r in switch n { case .defID: id = try r.guid(); case .value: let n = try self.value(&r); v.bool = v.bool ?? n.bool; v.text = v.text ?? n.text; v.guid = v.guid ?? n.guid
            case .varValue: try self.each(.VariableData, &r) { n, r in if n == .value { try self.each(.VariableAnyValue, &r) { n, r in switch n {
              case .boolValue: v.bool = try r.bool()
              case .textValue: v.text = try r.string()
              case .alias: v.follow = try self.link(&r)
              case .textDataValue: var q = PropsData(); try self.textData(&r, nil, &q); v.text = q.text; v.styles = q.charStyles; v.table = q.styleTable
              case .slotContentIdValue: try self.each(.SlotContentId, &r) { n, r in if n == .guid { v.guid = try r.guid() } }
              case .symbolIdValue: try self.each(.SymbolId, &r) { n, r in if n == .guid { v.guid = try r.guid() } }
              default: break } } } }
            case .legacyDerivedTextData: v.glyphs = try self.glyphs(.DerivedTextData, &r); default: break } }
          a[id] = v }
        p.assigns = a
      default: try self.flow(n, &r, &p) } }
  }
  func load(_ i: Int) throws -> Props {
    if let c = cache[i] { return c }
    let p: Props
    if let e = doc.edits[i] {   // edited layers must keep their edits after the cache is cleared
      p = try e.withUnsafeBytes { raw -> Props in guard let b = raw.bindMemory(to: UInt8.self).baseAddress else { throw FigError.truncated }; var r = Reader(b, count: raw.count); return try props(&r, e) }
    } else {
      p = try doc.message.withUnsafeBytes { raw -> Props in
        var r = Reader(raw.bindMemory(to: UInt8.self).baseAddress!, count: doc.nodes[i].upperBound, pos: doc.nodes[i].lowerBound)
        return try props(&r, nil) }
    }
    cache[i] = p; return p
  }
  func styled(_ g: GUID?) -> [Paint]? { guard let g, let i = byGUID[g] else { return nil }; return (try? load(i))?.fills }

  /// One enclosing instance: its overrides by path, and where we are below it.
  struct Scope { var over: Table, derived: Table, path: PathKey, assigns: [GUID: PropValue], host = -1
    /// Size of what is inside, and of where the instance sits, compared with how they were drawn.
    var inside: CGFloat = 1, outside: CGFloat = 1
    /// Components and slots being shown. One that holds itself is damage and would never end.
    var open: [GUID] = []
    /// A prototype shows another state of another size here, so places and sizes worked out for the first one don't hold.
    var loose = false
    /// In another state, layers go by the ids they had in the first one, so that what a copy changes still reaches them.
    var stands: Standing?
    /// This copy speaks of the layers by their own ids, though they are those of another variant than the one inside it has in the file: Figma worked it out for the variant that shows.
    /// So does an instance in an instance about itself: its changes are about the layers of its own variant, and another one shown there has other layers. In real files they aren't carried over
    /// (5 of 5 texts with words of their own; a line that was hidden shows again).
    var exact = false
    /// What the outermost copy itself says about the properties of this one. Contents of a slot named there are that copy's own.
    var own: [GUID: PropValue]?
    /// The layers below were put in a slot by the copy, so they are ordinary layers.
    var free = false }

  /// Layers built for the page on show. Components inside components can multiply without end.
  private func build(counted i: Int, _ scopes: [Scope], _ depth: Int, _ stage: Stage?) throws -> Node { if tally.value >= Self.most { Leftovers.settle(); let n = tally.value; if n >= Self.most, n >= Memo.of(self)?.roof ?? 0 { throw FigError.badSchema("too many layers") } }; return try build(i, scopes, depth, stage) }
  /// With a `stage`, component copies show the state they are in while a prototype plays.
  func build(_ i: Int, _ scopes: [Scope], _ depth: Int, _ stage: Stage? = nil) throws -> Node {
    var p = try load(i); let grown = scopes.last?.inside ?? 1; if modes.on, modes.check() { p = try load(i) }
    let out = modes.outside(i, first: depth <= 1 && scopes.isEmpty, taken: stage?.lent[i], stage?.values), played = out?.play != nil
    if grown != 1 { p.enlarge(grown) }
    let given0 = p.overrideKey ?? guid(of: i), stands = scopes.last?.stands, key = stands?.names[given0] ?? given0; var slot: GUID?, slotDef: GUID = 0; let base = scopes.lastIndex { $0.free }.map { $0 + 1 } ?? 0
    let inner = scopes.map { s in var s = s; s.path.append(s.exact ? given0 : key); return s }; var given = Props()   // what enclosing instances change on this one
    for s in inner.reversed() { if var o = s.exact ? s.over[s.path] : said(s, stands, key, i) { if s.inside != 1 { o.enlarge(s.inside) }; if let z = o.size, !o.sizeStands, p.type == "INSTANCE", let f = o.factor ?? p.factor, f != 1 { o.size = CGSize(width: z.width * f, height: z.height * f) }; if p.type == "INSTANCE" { given.merge(o) }; p.shed(o); p.merge(o) } }      // outermost wins
    // Only a scaled copy that stands by itself multiplies what the variable is worth. In a copy of the component around it, it is as large as the variable says (15 of 15 in real files).
    if scopes.count > base, p.times != nil { p.times = nil }
    for r in p.refs ?? [] {
      guard let v = scopes.last?.assigns[r.def] else { continue }
      // Both kinds of properties can follow a variable, with the modes in force at the copy.
      if let g = v.follow, let w = out, w.play != nil, let now = modes.fresh(g, w) {
        if r.field == "VISIBLE", let b = now.shows { p.visible = b; p.moved = true; continue }
        if r.field == "TEXT_DATA", let t = Self.value(now) { p.text = t; p.words = (p.words ?? [:]).merging([11: .text(t)]) { $1 }; p.moved = true; continue } }
      switch r.field { case "VISIBLE": if let b = v.bool { p.visible = b }
      case "TEXT_DATA": if let t = v.text { if t != p.text { p.charStyles = v.styles; p.styleTable = v.table }; p.text = t; if let g = v.glyphs { p.glyphs = g; p.decorations = [] } }
      case "OVERRIDDEN_SYMBOL_ID": if let g = v.guid, byGUID[g] != nil { p.swapped = g }
      case "SLOT_CONTENT_ID": if let g = v.guid, byGUID[g] != nil { slot = g; slotDef = r.def }
      default: break }
    }
    var drawnAt: CGSize?
    for s in inner.reversed() { if var d = s.derived[s.path] { if s.loose { drawnAt = d.size; d = d.lettersOnly() }; if s.outside != 1 { d.enlarge(s.outside) }; if doc.edits[i] != nil { outdated(i, s, &d, p.refs, scopes.last?.assigns) }; if p.type == "INSTANCE" { given.merge(d) }; p.shed(d); p.merge(d); if d.size != nil, p.sizeStands { p.sizeStands = false } } }
    if let f = styled(p.fillStyle) { p.fills = f }
    if let f = styled(p.strokeStyle) { p.strokes = f }
    var loose = false, now: Standing?, exact: [Bool]?
    // The variant a copy follows a variable to, and over that the state it is in while a prototype plays.
    if p.type == "INSTANCE", modes.numbers || played, !modes.still, let l = p.follows, let w = modes.inside(p, out), let at = (p.swapped ?? p.symbol).flatMap({ byGUID[$0] }), let to = modes.followed(l, from: at, w) {
      // Copies around it that were worked out for this variant already, as Figma leaves them.
      let new = scopes.count > base ? try standing(p.stood.flatMap { byGUID[$0] } ?? at, to).fresh : [], known = new.isEmpty ? [] : inner.map { s in new.contains { k in var w = s.path; w.append(k); return s.derived[w] != nil || s.over[w] != nil } }, ready = known.contains(true)
      if let t = try turn(&p, &given, to: to, grown, ready: ready) { now = t; loose = !ready; p.moved = true; if ready { p.agreed = true; exact = known } } }
    // Words that a copy says itself were arranged for the other variant.
    if stands != nil, modes.numbers || played, p.type == "TEXT", p.glyphs != nil { p.words = p.words ?? [:]; p.moved = true }
    if let stage, p.type == "INSTANCE" { if let t = try stage.turn(i, &p, &given, scopes, inner, grown, self, modes.inside(p, out)) { now = t; loose = true } }
    var way = modes.inside(p, out); if let way, p.type != "INSTANCE" { modes.dress(&p, way, grown, record: i) }
    let node = Node(p, i); node.tally = tally; tally.add(1)
    node.insideInstance = scopes.count > base
    guard depth < 64, depth == 0 || p.type != "CANVAS" else { return node }; let open = scopes.last?.open ?? []
    if p.type == "INSTANCE" {
      defer { if let way, node.p.same(p) { modes.dress(&node.p, way, grown, record: i) } }
      stage?.note(node, i, scopes, inner, depth, loose, self)
      guard let sid = p.swapped ?? p.symbol, let si = byGUID[sid], !open.contains(sid) else { return node }
      let sym = try load(si)
      var q = sym; q.guid = p.guid; q.type = "INSTANCE"; q.flow = q.flow?.inherited(); let inside = grown * (p.factor ?? 1)
      if inside != 1 { q.enlarge(inside) }
      if let a = q.size, let b = p.size, abs(a.width - b.width) + abs(a.height - b.height) > 0.01 { q.fillGeo = nil; q.strokeGeo = nil }   // drawn for another size
      // A copy's record repeats the look of its component as it was when the file was saved. What really differs is among its overrides,
      // so the look comes from the component as it is now. The record only says where the copy is, and has the outlines at its size.
      if sid == p.symbol, doc.edits[si] == nil { if let g = p.fillGeo { q.fillGeo = g; q.geoScale = p.geoScale }; if let g = p.strokeGeo { q.strokeGeo = g; if q.fillGeo?.isEmpty != false { q.geoScale = p.geoScale } } }
      q.mask = p.mask; q.pinned = p.pinned; q.absolute = p.absolute; if let f = p.flow?.placed() { if p.swapped != nil, p.swapped != p.symbol { f.least = nil; f.most = nil }; q.flow = q.flow.map(f.over) ?? f }; q.factor = p.factor; q.symbol = p.symbol; q.swapped = p.swapped; q.assigns = p.assigns; q.refs = p.refs; q.overrides = p.overrides; q.derived = p.derived; q.overrideKey = p.overrideKey
      if modes.on || played { q.settleVars(p) }; if let w = p.stood { q.stood = w; q.moved = p.moved; q.agreed = p.agreed }
      let own = try load(i), t = tables[i] ?? (Table(self, own.overrides), Table(self, own.derived, worked: true))
      tables[i] = t; q.size = p.size
      // What a copy says about itself goes by the variant that the file has.
      let selves = [PathKey(), PathKey(sid), PathKey(sym.overrideKey ?? sid)] + (now.map { w in [PathKey(guid(of: w.from))] + ((try? load(w.from))?.overrideKey.map { [PathKey($0)] } ?? []) } ?? [])
      for key in selves { if var o = now == nil ? t.over[key] : try t.over.left(key, { f in try self.disagreed(f, now!.from, now!.to) }) { if inside != 1 { o.enlarge(inside) }; o.size = nil; o.sizeStands = false; o.sizeSaid = nil     // the record says how large it is
        // Colours that follow a variable are written down twice, and the copy's own record has the newer value.
        func same(_ a: [Paint]?, _ b: [Paint]?) -> Bool { guard sid == p.symbol, let a, let b, a.count == b.count else { return false }; return zip(a, b).allSatisfy { $0.colorVar != nil && $0.colorVar == $1.colorVar } }
        if same(o.fills, own.fills) { o.fills = own.fills }; if same(o.strokes, own.strokes) { o.strokes = own.strokes }
        if sid == p.symbol, o.ownCorners != nil, o.radii == nil { o.radii = own.radii }     // set by a variable: only the record has the number
        q.shed(o); q.merge(o); if p.times != nil { q.settleVars(p) } } }     // the record says how large it is, also by which variable
      if sid == p.symbol { q.fills = q.fills ?? own.fills; q.strokes = q.strokes ?? own.strokes; q.radii = q.radii ?? own.radii; q.noClip = q.noClip ?? own.noClip }
      q.shed(given); q.merge(given); (q.name, q.visible, q.size, q.transform) = (p.name, p.visible, p.size, p.transform)     // overrides give the size before scaling
      if let f = styled(q.fillStyle) { q.fills = f }
      if let f = styled(q.strokeStyle) { q.strokes = f }
      if modes.on || played { way = modes.inside(q, out); if let way { modes.dress(&q, way, inside, place: grown, record: i) } }
      node.p = q
      var scope = Scope(over: t.over, derived: t.derived, path: PathKey(), assigns: p.assigns ?? [:], host: i, inside: inside, outside: grown, open: open + [sid])
      scope.own = scopes.count > base ? inner[base].over[inner[base].path]?.assigns : p.assigns
      let ids = kids[sid] ?? []; node.hasChildren = !ids.isEmpty
      if !ids.isEmpty { scope.loose = loose; scope.stands = now; scope.exact = now != nil && node.insideInstance; var below = inner + [scope]; if let exact { for (k, e) in exact.enumerated() where e { below[k].exact = true } }; if loose { for k in below.indices { below[k].loose = true } } else if let b = p.size, drawnAt.map({ abs($0.width - b.width) + abs($0.height - b.height) < 0.5 }) ?? true { for k in below.indices { below[k].loose = false } }; let all = below, around = way; node.loader = (ids.count, { [weak self, weak stage] k in guard let self else { throw FigError.truncated }; return try self.modes.within(around) { try self.build(counted: ids[k], all, depth + 1, stage) } })
        // Figma works nothing out for layers nobody sees, such as an icon that is switched off. When one is shown, what is in it has to fit the size it has here.
        // The same goes for a copy that shows another variant than the file has: its contents come as they are in that one.
        // Not where a copy around it says how they are there.
        let bare = now != nil && exact == nil
        if bare || (own.derived?.entries.isEmpty ?? true) && !loose, let a = sym.size, let b = p.size, a.width > 0 || a.height > 0, abs(a.width * inside - b.width) + abs(a.height * inside - b.height) > 0.5, let plain = node.loader {
          var made: [Node]?; let from = CGSize(width: a.width * inside, height: a.height * inside)
          node.loader = (plain.count, { [weak self, weak node] k in guard let self else { throw FigError.truncated }
            if made == nil { let l = try (0..<plain.count).map(plain.make); made = node.map { self.fit(bare: l, in: $0, from: from, to: b, inside, sure: bare) } ?? l }; return made![k] }) } }
    } else {
      // Paths address layers by their own key, so plain frames do not add a path step.
      // A slot shows the layers that were put into this copy; those belong to whatever holds the copy.
      var scopes = scopes
      if let s = slot, open.contains(s) { return node }
      let mine = slot != nil && scopes.last?.own?[slotDef]?.guid == slot
      if mine, let s = slot { node.slotted = byGUID[s] ?? -1; holders[s] = scopes[base].host }
      // What was put in a slot may well be a copy of the same component. Only contents that hold themselves would never end.
      if let s = slot { let open = open.filter { g in byGUID[g].map { kind($0) } != "SYMBOL" }, was = scopes.removeLast(); scopes.append(Scope(over: Table(self, nil), derived: Table(self, nil), path: PathKey(), assigns: was.assigns, inside: grown, outside: grown, open: open + [s], free: mine)) }
      let ids = kids[slot ?? guid(of: i)] ?? []; node.hasChildren = !ids.isEmpty
      if !ids.isEmpty { let scopes = scopes, around = way; node.loader = (ids.count, { [weak self, weak stage] k in guard let self else { throw FigError.truncated }; return try self.modes.within(around) { try self.build(counted: ids[k], scopes, depth + 1, stage) } }) }
    }
    return node
  }
  /// Layers just made for a copy that has another size than its component, while the file says nothing about them. Only for showing: the file stays as it is.
  /// `sure`: nothing can have put them in order before.
  private func fit(bare l: [Node], in n: Node, from a: CGSize, to b: CGSize, _ k: CGFloat, sure: Bool = false) -> [Node] {
    guard fitsBare else { return l }; let box = Node(n.p, n.index); box.insideInstance = n.insideInstance; box.parent = n.parent; box.children = l; guard sure || untouched(box, k) else { return l }
    let late = box.p.sizeWas; box.p.size = b; box.p.sizeWas = a; box.p.moved = true; modes.settle(box, played: true); _ = late; return box.children }
  public func paints(_ i: Int) throws -> [Paint] {
    var out: [Paint] = []
    try node(i) { f, r in if f == .fillPaints || f == .strokePaints { out += try r.list { try self.paint(&$0) } } }
    return out
  }
  /// The page with no layers yet, plus its layer indices, so a window can fill in progressively.
  public func emptyPage(_ n: Int) throws -> (Node, [Int]) { (Node(try load(pages[n]), pages[n]), kids[heads[pages[n]].guid] ?? []) }
  /// Forget decoded layers from the previous page. Edits live in the document, not here.
  /// So many layers may stay while a whole file is worked on. Beyond that, those that are done go: they take about 5 KB each, and with 400 000 no more can be made.
  static let plenty = 120_000
  /// During work on a whole file: what was read is let go of now and then, or it would all be held at once. Only between two pieces of work.
  func lighten() { guard cache.count > 40_000 else { return }; Leftovers.drop((cache, tables)); cache = [:]; tables = [:] }
  public func trim() { shelfBefore = nil; if cache.count > 1000 { Leftovers.drop((cache, tables)) }; cache = [:]; tables = [:]; reshaped = [:]; modes.trim() }
  public func layer(_ i: Int) throws -> Node { try build(i, [], 1) }
  public func page(_ n: Int) throws -> Node { try build(pages[n], [], 0) }
}


/// Large things nobody needs any more, freed on a thread of their own.
enum Leftovers {
  private static let queue = DispatchQueue(label: "leftovers", qos: .userInitiated)
  private static let lock = NSLock(); nonisolated(unsafe) private static var pile: [Any] = []
  static func drop(_ v: Any) {
    lock.lock(); pile.append(v); let first = pile.count == 1; lock.unlock(); guard first else { return }
    queue.async { autoreleasepool { lock.lock(); var l = pile; pile = []; lock.unlock(); l.removeAll() } } }
  /// Waits until everything dropped so far is gone.
  static func settle() { queue.sync {} }
}
/// Counts from any thread.
final class Tally: @unchecked Sendable {
  private let lock = os_unfair_lock_t.allocate(capacity: 1); private var n = 0
  init() { lock.initialize(to: os_unfair_lock()) }
  deinit { lock.deallocate() }
  func add(_ d: Int) { os_unfair_lock_lock(lock); n += d; os_unfair_lock_unlock(lock) }
  var value: Int { os_unfair_lock_lock(lock); defer { os_unfair_lock_unlock(lock) }; return n }
}

extension Paint { /// A picture, or a video, which shows as one.
  var pictured: Bool { type == 5 || type == 7 } }
