import Foundation

/// Fields the scene decodes, named as in the schema. Anything else is stepped over without a call.
/// No String raw values: `==` would then compare text.
enum F: UInt8, CaseIterable {
  case none
  case guid, type, name, visible, opacity, cornerRadius, strokeWeight, fontName, fontSize, stackMode, stackSpacing, blendMode, size, transform
  case rectangleTopLeftCornerRadius, rectangleTopRightCornerRadius, rectangleBottomRightCornerRadius, rectangleBottomLeftCornerRadius
  case fillPaints, strokePaints, fillGeometry, strokeGeometry, effects, frameMaskDisabled, resizeToFit, mask, overrideKey, overriddenSymbolID, styleID
  case styleIdForFill, styleIdForStrokeFill, guidPath, guids, derivedSymbolData, symbolData, symbolID, symbolOverrides, textData, derivedTextData
  case componentPropRefs, componentPropAssignments, defID, componentPropNodeField, value, varValue, legacyDerivedTextData
  case boolValue, textValue, guidValue, textDataValue, symbolIdValue, colorValue, alias, assetRef, key, parentIndex
  case color, colorVar, stops, imageScaleMode, scale, originalImageWidth, image, hash, offset, radius, commandsBlob, windingRule
  case truncationStartIndex, emojiCodePoints
  case glyphs, position, firstCharacter, rotation, characters, characterStyleIDs, styleOverrideTable
  case stackPositioning, rectangleCornerRadiiIndependent
  case strokeAlign, strokeCap, strokeJoin, miterLimit, dashPattern, borderTopWeight, borderRightWeight, borderBottomWeight, borderLeftWeight, borderStrokeWeightsIndependent
  case cornerSmoothing, maskType, maskIsOutline, backgroundColor, arcData, startingAngle, endingAngle, innerRadius, decorations, rects
  case spread, showShadowBehindNode, blurOpType, startOffset, endOffset, startRadius, noiseSize, noiseType, density, secondaryColor, paintFilter
  case parameterConsumptionMap, variableField, propRefValue, defId, uniformScaleFactor, slotContentIdValue
  case transformModifiers, count, repeatType, axis, unitType, order
  case tint, shadows, highlights, detail, exposure, vignette, temperature, vibrance, contrast, brightness
  case stackHorizontalPadding, stackVerticalPadding, stackPaddingRight, stackPaddingBottom, stackPrimaryAlignItems, stackCounterAlignItems, stackPrimarySizing, stackCounterSizing
  case stackChildPrimaryGrow, stackChildAlignSelf, stackWrap, stackCounterSpacing, stackCounterAlignContent, minSize, maxSize, bordersTakeSpace, stackReverseZIndex, stackLayoutVersion
  case horizontalConstraint, verticalConstraint, textAutoResize, targetAspectRatio, proportionsConstrained
  case gridRows, gridColumns, gridRowsSizing, gridColumnsSizing, gridRowGap, gridColumnGap, gridAutoTracks, gridReflowEnabled, gridRowAnchor, gridColumnAnchor, gridRowSpan, gridColumnSpan, gridChildVerticalAlign, gridChildHorizontalAlign
  case variableSetID, variableDataValues, entries, modeID, variableData, variableSetModes, id, sortPosition
  case sourceNodeId, spacing, patternSpacing, patternTileType, horizontalAlignment, verticalAlignment
  case variableModeBySetMap, variableModeID, variableConsumptionMap, styleType, styleIdForEffect, styleIdForText, stopsVar, radiusVar, spreadVar, xVar, yVar, fontStyleValue, asString, asFloat
  case backgroundOpacity, backgroundEnabled, locked, lockMode
  case dynamicStrokeSettings, frequency, wiggle, smoothen, strokeBrushGuid, strokeSeed, scatterStrokeSettings, gap, angularJitter, sizeJitter, stretchStrokeSettings, orientation, variableWidthPoints, ascent, descent, pathTrim, skewX, skewY
  case seed, clipToShape, refractionRadius, refractionIntensity, specularAngle, specularIntensity, chromaticAberration
  case hangingPunctuation, hangingList
  case isStateGroup
  case textDecoration, textDecorationStyle, textDecorationFillPaints
  case vectorData
  case animatedImage, animationFrame
  case rotationOrigin
  case startRadiusVar, refractionRadiusVar, refractionIntensityVar, specularAngleVar, specularIntensityVar, chromaticAberrationVar, noiseSizeXVar, noiseSizeYVar, densityVar, effectOpacityVar
}
/// Messages the scene decodes. Case names match the schema.
enum D: Int, CaseIterable {
  case NodeChange, Paint, Image, VariableData, VariableAnyValue, VariableID, AssetRef, VariableSetID, VariableDataValues, VariableDataValuesEntry, VariableSetMode
  case Effect, Path, Glyph, DerivedTextData, TextData, StyleId, ComponentPropValue, GUIDPath, SymbolData, ComponentPropRef, ComponentPropAssignment, SymbolId, ArcData, Decoration, PaintFilterMessage, TransformModifier, VariableDataMap, VariableDataMapEntry, OptionalVector, PropRefValue, SlotContentId, VariableModeBySetMap, VariableModeBySetMapEntry, ColorStopVar, VariableFontStyle, DynamicStrokeSettings, ScatterStrokeSettings, StretchStrokeSettings, VariableWidthPoint, VectorData
}

/// The schema flattened to small integers, so stepping over a field needs no reference counting or string comparison.
/// Every read is still checked against the end of the buffer.
final class Plan {
  enum Kind: UInt8 { case unknown, byte, varuint, float, string, int64, varuints, floats, empty, structure, message }
  /// `holds`: an id, or something with ids in it.
  struct Op { var kind = Kind.unknown, array = false, tag = F.none, holds = false, n: Int32 = 0 }
  private struct Span { var first: Int32, count: Int32 }
  typealias Ptr = UnsafePointer<UInt8>
  static let maxDepth = 64       // nesting is untrusted: stop before the stack runs out. The large test files open well within this.
  private let ops: UnsafeMutablePointer<Op>, spans: UnsafeMutablePointer<Span>, single: UnsafeMutablePointer<Op>, defCount: Int
  private let names: [String]
  private var known = [Int](repeating: -1, count: D.allCases.count)

  init(_ defs: [Definition], _ index: [String: Int]) {
    names = defs.map(\.name); defCount = defs.count
    // Structures that hold nothing, however they are nested, take no bytes, so reading them could go on without end.
    var hollow = defs.map { $0.kind == .structure }, again = true
    while again { again = false; for i in defs.indices where hollow[i] { if defs[i].fields.contains(where: { $0.isArray || $0.type < 0 || !hollow[$0.type] }) { hollow[i] = false; again = true } } }
    // Where ids can be: https://github.com/evanw/kiwi, the schema says it.
    var ided = defs.map { $0.kind == .structure && $0.name == "GUID" && $0.fields.count == 2 && $0.fields.allSatisfy { !$0.isArray && ($0.type == -3 || $0.type == -4) } }, more = true
    while more { more = false; for i in defs.indices where !ided[i] && defs[i].kind != .enumeration { if defs[i].fields.contains(where: { $0.type >= 0 && ided[$0.type] }) { ided[i] = true; more = true } } }
    func leaf(_ t: Int) -> Op { var o = bare(t); o.holds = t >= 0 && ided[t]; return o }
    func bare(_ t: Int) -> Op {
      switch t {
      case -1, -2: return Op(kind: .byte)
      case -3, -4: return Op(kind: .varuint)
      case -5: return Op(kind: .float)
      case -6: return Op(kind: .string)
      case -7, -8: return Op(kind: .int64)
      default:
        let d = defs[t]
        if d.kind == .enumeration { return Op(kind: .varuint) }
        if d.kind == .message { return Op(kind: .message, n: Int32(t)) }
        if hollow[t] { return Op(kind: .empty) }
        func plain(_ f: Field) -> Kind { f.isArray ? .unknown : f.type == -5 ? .float : f.type == -3 || f.type == -4 || (f.type >= 0 && defs[f.type].kind == .enumeration) ? .varuint : .unknown }
        if d.fields.allSatisfy({ plain($0) == .float }) { return Op(kind: .floats, n: Int32(d.fields.count)) }
        if d.fields.allSatisfy({ plain($0) == .varuint }) { return Op(kind: .varuints, n: Int32(d.fields.count)) }
        return Op(kind: .structure, n: Int32(t)) }
    }
    let tags = Dictionary(uniqueKeysWithValues: F.allCases.map { ("\($0)", $0) })
    func op(_ f: Field) -> Op { var o = leaf(f.type); o.array = f.isArray; o.tag = tags[f.name] ?? .none; return o }
    var all: [Op] = [], table: [Span] = []
    for d in defs {
      let list: [Op] = d.kind == .message ? d.byID.map { $0.map(op) ?? Op() } : d.kind == .structure ? d.fields.map(op) : []
      table.append(Span(first: Int32(all.count), count: Int32(list.count))); all += list
    }
    ops = .allocate(capacity: max(all.count, 1)); ops.initialize(from: all, count: all.count)
    spans = .allocate(capacity: max(table.count, 1)); spans.initialize(from: table, count: table.count)
    let ones = defs.indices.map(leaf)
    single = .allocate(capacity: max(ones.count, 1)); single.initialize(from: ones, count: ones.count)
    for d in D.allCases { if let i = index["\(d)"], defs[i].kind == .message { known[d.rawValue] = i } }
  }
  deinit { ops.deallocate(); spans.deallocate(); single.deallocate() }

  func def(_ d: D) throws -> Int { let i = known[d.rawValue]; guard i >= 0 else { throw FigError.badSchema("\(d)") }; return i }
  @inline(__always) func op(_ def: Int, _ id: Int) throws -> Op {
    let s = spans[def]
    guard id < Int(s.count) else { throw FigError.unknownField(names[def], id) }
    let o = ops[Int(s.first) + id]
    guard o.kind != .unknown else { throw FigError.unknownField(names[def], id) }
    return o
  }
  /// The parts of a structure, one after the other.
  func each(_ def: Int, _ f: (Op) throws -> Void) rethrows { let s = spans[def]; for i in 0..<Int(s.count) { try f(ops[Int(s.first) + i]) } }
  /// The step for one value of a schema type, not counting `isArray`.
  func one(_ t: Int) -> Op {
    switch t {
    case -1, -2: return Op(kind: .byte)
    case -3, -4: return Op(kind: .varuint)
    case -5: return Op(kind: .float)
    case -6: return Op(kind: .string)
    case -7, -8: return Op(kind: .int64)
    default: precondition(t >= 0 && t < defCount); return single[t] }
  }

  @inline(__always) static func varuint(_ p: inout Ptr, _ end: Ptr) throws -> Int {
    guard p < end else { throw FigError.truncated }
    var b = Int(p.pointee); p += 1
    if b < 128 { return b }
    var r = b & 127, s = 7
    while true {
      guard p < end else { throw FigError.truncated }
      b = Int(p.pointee); p += 1; r |= (b & 127) << s; s += 7
      if b < 128 || s >= 35 { return r }
    }
  }
  @inline(__always) private static func float(_ p: Ptr, _ end: Ptr) throws -> Ptr {
    guard p < end else { throw FigError.truncated }
    if p.pointee == 0 { return p + 1 }
    guard end - p >= 4 else { throw FigError.truncated }
    return p + 4
  }
  func skip(_ o: Op, _ start: Ptr, _ end: Ptr, _ depth: Int = 0) throws -> Ptr {
    var p = start
    guard o.array else { return try value(o, p, end, depth) }
    let n = try Self.varuint(&p, end)
    if o.kind == .empty { return p }
    guard n <= end - p else { throw FigError.truncated }    // every element takes at least one byte
    if o.kind == .byte { return p + n }
    for _ in 0..<n { p = try value(o, p, end, depth) }
    return p
  }
  func value(_ o: Op, _ start: Ptr, _ end: Ptr, _ depth: Int) throws -> Ptr {
    var p = start
    switch o.kind {
    case .byte: guard p < end else { throw FigError.truncated }; return p + 1
    case .varuint: _ = try Self.varuint(&p, end); return p
    case .float: return try Self.float(p, end)
    case .string:
      while p < end { if p.pointee == 0 { return p + 1 }; p += 1 }
      throw FigError.truncated
    case .int64:
      for i in 0..<9 { guard p < end else { throw FigError.truncated }; let b = p.pointee; p += 1; if b & 128 == 0 || i == 8 { break } }
      return p
    case .varuints: for _ in 0..<o.n { _ = try Self.varuint(&p, end) }; return p
    case .floats: for _ in 0..<o.n { p = try Self.float(p, end) }; return p
    case .empty: return p
    case .structure:
      guard depth < Self.maxDepth else { throw FigError.badSchema("nesting") }
      let s = spans[Int(o.n)]
      for i in 0..<Int(s.count) { p = try skip(ops[Int(s.first) + i], p, end, depth + 1) }
      return p
    case .message:
      guard depth < Self.maxDepth else { throw FigError.badSchema("nesting") }
      while true { let id = try Self.varuint(&p, end); if id == 0 { return p }; p = try skip(op(Int(o.n), id), p, end, depth + 1) }
    case .unknown: throw FigError.badSchema("unknown")
    }
  }
}
extension Reader {
  @inline(__always) mutating func skip(_ plan: Plan, _ o: Plan.Op) throws { pos = try plan.skip(o, base + pos, base + count) - base }
}
