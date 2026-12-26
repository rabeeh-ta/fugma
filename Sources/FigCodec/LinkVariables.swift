import CoreGraphics
import Foundation

/// Actions that change variables, and those that depend on a condition. They are read and played. Fugma doesn't write them: there was no file to see how Figma does.
/// https://help.figma.com/hc/en-us/articles/14506587589399, /15253268379799 and /15253220891799
extension Link {
  /// The If or the Else of a condition.
  public struct Block { public enum Test { case otherwise, value(Modes.Value), unknown }
    public var test: Test, actions: [Action]; public init(test t: Test, actions a: [Action]) { test = t; actions = a } }
}
extension Link.Action {
  /// This and everything that could happen instead, however deep.
  public var all: [Link.Action] { if case .when(let l) = kind { return [self] + l.flatMap { $0.actions.flatMap(\.all) } }; return [self] }
}
extension Link {
  /// All that could happen, also under a condition.
  public var every: [Action] { actions.flatMap(\.all) }
  /// It can change what variables are worth.
  public var sets: Bool { every.contains { switch $0.kind { case .set, .mode: return true; default: return false } } }
}
extension Stage {
  /// The actions a condition leads to: those of the first block that is met, else the ones for everything else.
  /// nil when a condition on the way there can't be worked out, because nobody knows then which ones are right.
  public func chosen(_ l: [Link.Block], at n: Node?, _ now: PlayValues?) -> [Link.Action]? {
    for b in l { switch b.test { case .otherwise: return b.actions; case .unknown: return nil; case .value(let v): guard let yes = meets(v, at: n, now) else { return nil }; if yes { return b.actions } } }; return [] }
  /// Whether anything comes out of a value. If not, a variable stays as it is.
  public func works(_ v: Modes.Value, at n: Node?, _ now: PlayValues?) -> Bool { scene.modes.worth(v, picks(at: n, now), now) != nil }
}

extension Scene {
  /// An action with variables or conditions. nil for all others, and for one whose variable isn't there.
  func played(_ a: [String: Data], _ depth: Int = 0) throws -> Link.Action? {
    switch try name("ConnectionType", a["connectionType"]) {
    case "SET_VARIABLE":
      // Older files have the variable and the value without its kind.
      let to = try a["targetVariable"].flatMap { modes.target("VariableID", try fields("PrototypeVariableTarget", $0)["id"]) } ?? modes.guid(a["targetVariableID"])
      let said = try a["targetVariableData"] ?? a["targetVariableValue"].map { try rewrite("VariableData", Data([0]), ["value": $0]) }
      // What is set isn't a variable but something else, in a form nobody here has seen.
      if to == nil, let t = a["targetVariable"], try fields("PrototypeVariableTarget", t)["nodeFieldAlias"] != nil { return Link.Action(kind: .set(0, .unread)) }
      guard let to, let said else { return nil }; return Link.Action(kind: .set(to, modes.value(said) ?? .unread))
    case "SET_VARIABLE_MODE":
      guard let s = try modes.target("VariableSetID", a["targetVariableSetID"]) ?? a["targetVariableSetKey"].flatMap({ modes.set(key: try read($0) { try $0.string() }) }), let m = modes.guid(a["targetVariableModeID"]) else { return nil }; return Link.Action(kind: .mode(s, m))
    case "CONDITIONAL":
      // Older ones may say it in another field, which no file here has.
      guard depth < 8, a["conditionalActions"] != nil || a["conditions"] == nil else { return Link.Action(kind: .when([.init(test: .unknown, actions: [])])) }
      return Link.Action(kind: .when(try items("ConditionalActions", a["conditionalActions"]).map { d in let f = try fields("ConditionalActions", d)
        let l = try items("PrototypeAction", f["actions"]).compactMap { d in let x = try fields("PrototypeAction", d); return try action(x) ?? played(x, depth + 1) }
        return Link.Block(test: f["condition"].map { modes.value($0).map { .value($0) } ?? .unknown } ?? .otherwise, actions: l) }))
    default: return nil } }
  private func name(_ type: String, _ d: Data?) throws -> String? { guard let d, let i = doc.schema.index[type] else { return nil }; let v = try read(d) { try $0.varuint() }; return doc.schema.defs[i].fields.first { $0.id == v }?.name }
}
