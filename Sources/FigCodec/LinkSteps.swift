import Foundation

/// The steps of a link: what they are called, and what has to be kept when they change places.
extension Scene {
  /// What Figma calls a step that Fugma can't change.
  func deed(_ f: [String: Data]) -> String {
    func word(_ type: String, _ k: String) -> String? { guard let d = f[k], let i = doc.schema.index[type], let v = try? read(d, { try $0.varuint() }) else { return nil }; return doc.schema.defs[i].fields.first { $0.id == v }?.name }
    switch word("ConnectionType", "connectionType") {
    case "SET_VARIABLE": return "Set variable"
    case "SET_VARIABLE_MODE": return "Set variable mode"
    case "CONDITIONAL": return "Conditional"
    case "UPDATE_MEDIA_RUNTIME":
      switch word("MediaAction", "mediaAction") { case "PLAY", "PAUSE", "TOGGLE_PLAY_PAUSE": return "Play/pause video"; case "MUTE", "UNMUTE", "TOGGLE_MUTE_UNMUTE": return "Mute/unmute video"; case "SKIP_TO": return "Set to specific time"
      case "SKIP_FORWARD": return "Jump forward in time"; case "SKIP_BACKWARD": return "Jump backward in time"; default: return "Video" }
    case "OBJECT_ANIMATION", "UPDATE_ANIMATION_TIMELINE_STATE": return "Animation"
    default: return "Something else" } }
  /// In a copy, a step that doesn't say what it does takes that from the step at the same place in the component. Once the places change, it has to say it.
  func spoken(_ n: Node, _ l: [Data]) throws -> [Data] {
    guard n.insideInstance || n.p.type == "INSTANCE", let i = doc.schema.index["ConnectionType"], let none = doc.schema.defs[i].fields.first(where: { $0.name == "NONE" }) else { return l }
    return try l.map { d in try fields("PrototypeAction", d)["connectionType"] == nil ? rewrite("PrototypeAction", d, ["connectionType": encoded(none.id)]) : d } }
}

extension LinkItem {
  /// The steps that lead to a layer.
  public func steps(to t: Int) -> [Int] { steps.indices.filter { if case .does(let a) = steps[$0] { return a.target == t }; return false } }
  /// The step that shows for the whole link: the first that leads somewhere, or else the first of all.
  public var lead: Step? { steps.first { if case .does(let a) = $0 { return a.target != nil }; return false } ?? steps.first }
  /// Where the link leads, each place once.
  public var goals: [Link.Action] { var seen = Set<Int>(); return steps.compactMap { if case .does(let a) = $0, let t = a.target, seen.insert(t).inserted { return a }; return nil } }
}
