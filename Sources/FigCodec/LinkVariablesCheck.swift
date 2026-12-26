import CoreGraphics
import Foundation

/// For tests: actions with variables and conditions, written the way the format describes them. No file showed how Figma itself writes them, so this is not used by the app.
extension Scene {
  private func some(_ t: String, _ f: [String: Data]) throws -> Data { try rewrite(t, Data([0]), f.mapValues { .some($0) }) }
  /// A value with its kind, or an expression.
  public func planted(_ v: Modes.Value) throws -> Data {
    func kind(_ v: Modes.Value) -> Modes.Kind { switch v { case .color: return .color; case .number: return .number; case .text: return .text; case .bool: return .bool; case .link(let g): return modes.variable(g)?.kind ?? .number; case .motion: return .timing
      case .formula(let f): if ["ADDITION", "SUBTRACTION", "MULTIPLY", "DIVIDE", "NEGATE"].contains(f.name) { return f.args.contains { kind($0) == .text } ? .text : .number }; return .bool } }
    guard case .formula(let f) = v else { return try modes.stored(v, kind(v)) }; let type = [Modes.Kind.number: "FLOAT", .text: "STRING"][kind(v)] ?? "BOOLEAN"
    let e = try some("Expression", ["expressionFunction": enumeration("ExpressionFunction", f.name), "expressionArguments": encoded(list: f.args.map(planted))])
    return try some("VariableData", ["value": some("VariableAnyValue", ["expressionValue": e]), "dataType": enumeration("VariableDataType", "EXPRESSION"), "resolvedDataType": enumeration("VariableResolvedDataType", type)]) }
  /// `older`: with the fields files had before, where a value doesn't say its kind.
  public func planted(set g: GUID, _ v: Modes.Value, older: Bool = false) throws -> Data {
    let d = try planted(v), kind = try enumeration("ConnectionType", "SET_VARIABLE"); if older { return try some("PrototypeAction", ["connectionType": kind, "targetVariableID": encoded(guid: g), "targetVariableValue": fields("VariableData", d)["value"] ?? Data([0])]) }
    return try some("PrototypeAction", ["connectionType": kind, "targetVariable": some("PrototypeVariableTarget", ["id": some("VariableID", ["guid": encoded(guid: g)])]), "targetVariableData": d]) }
  public func planted(mode m: GUID, of s: GUID) throws -> Data { try some("PrototypeAction", ["connectionType": enumeration("ConnectionType", "SET_VARIABLE_MODE"), "targetVariableSetID": some("VariableSetID", ["guid": encoded(guid: s)]), "targetVariableModeID": encoded(guid: m)]) }
  /// Blocks with a condition, or without one for everything else.
  public func planted(when l: [(Modes.Value?, [Data])]) throws -> Data {
    try some("PrototypeAction", ["connectionType": enumeration("ConnectionType", "CONDITIONAL"), "conditionalActions": encoded(list: l.map { c, a in var f = ["actions": encoded(list: a)]; if let c { f["condition"] = try planted(c) }; return try some("ConditionalActions", f) })]) }
  public func planted(_ k: Link.Kind, _ t: Int, move: String = "INSTANT_TRANSITION", time: Double = 0) throws -> Data {
    let n = [("NAVIGATE", Link.Kind.go), ("OVERLAY", .over), ("SWAP_STATE", .state)].first { "\($0.1)" == "\(k)" }?.0 ?? "NAVIGATE"; var f = try ["connectionType": enumeration("ConnectionType", "INTERNAL_NODE"), "navigationType": enumeration("NavigationType", n), "transitionNodeID": encoded(guid: guid(of: t)), "transitionType": enumeration("TransitionType", move)]
    if time > 0 { f["transitionDuration"] = encoded(CGFloat(time)); f["easingType"] = try enumeration("EasingType", "LINEAR") }; return try some("PrototypeAction", f) }
  /// A link that does all of this, one after the other.
  public func plant(_ n: Node, _ e: Link.Event = .click, wait: Double = 0, does l: [Data]) throws -> Step {
    try recorded { let made = try changeLink(n, nil, .add(.init(kind: .close))); if e != .click { _ = try changeLink(n, made.id, .when(e, wait: wait, keys: [])) }; _ = try changeLink(n, made.id, .plant(l)); _ = try changeLink(n, made.id, .removeStep(0)) } }
  /// Lets a variable decide a property of a copy, in the form a public file has.
  public func plant(_ n: Node, _ name: String, follows g: GUID) throws -> Step {
    guard let d = component(of: n).flatMap({ i in defs(setOf(i) ?? i).first { $0.name == name && !$0.gone } }) else { throw Refusal(message: "No such property") }
    let v = try some("VariableData", ["value": some("VariableAnyValue", ["alias": some("VariableID", ["guid": encoded(guid: g)])]), "dataType": enumeration("VariableDataType", "ALIAS"), "resolvedDataType": enumeration("VariableResolvedDataType", modes.variable(g)?.kind == .bool ? "BOOLEAN" : "TEXT_DATA")])
    return try recorded { if let r = recorder { note(n.index, r) }; var l = try items("ComponentPropAssignment", own(n.index)["componentPropAssignments"]).filter { modes.guid(try fields("ComponentPropAssignment", $0)["defID"]) != d.id }
      l.append(try some("ComponentPropAssignment", ["defID": encoded(guid: d.id), "varValue": v])); try patch(n.index, ["componentPropAssignments": encoded(list: l)]) } }
}
