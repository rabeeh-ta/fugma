import Foundation

/// The components of a file as groups to go into: by page, by the frame or section they lie in, and by the parts of a name with slashes. "Components in the same file, page, and frame" and
/// "components organized using the slash naming structure" are what Figma orders its Instance menu by: https://help.figma.com/hc/en-us/articles/360039150413
public struct PartTree {
  public struct Folder: Equatable, Sendable { public let name: String, count: Int }
  private let all: [(part: Library.Component, way: [String], name: String)]
  /// With components on one page only, that page isn't a group of its own.
  public init(_ l: [Library.Component], pages: [String]) {
    let one = Set(l.map(\.page)).count < 2
    all = l.map { c in let cut = c.name.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }, page = pages.indices.contains(c.page) ? pages[c.page] : ""
      return (c, (one || page.isEmpty ? [] : [page]) + (c.place.isEmpty ? [] : [c.place]) + cut.dropLast(), cut.last ?? c.name) } }
  /// For tests: components by their names and places alone.
  public init(names l: [(name: String, page: Int, place: String)], pages: [String]) { self.init(l.enumerated().map { .init(node: $0, name: $1.name, page: $1.page, place: $1.place, variants: 0, picture: $0) }, pages: pages) }
  /// What is in a group: the groups in it, in the order of the file, and the components that lie there themselves, each with the last part of its name.
  public func at(_ way: [String]) -> (folders: [Folder], parts: [(part: Library.Component, name: String)]) {
    var order: [String] = [], count: [String: Int] = [:], own: [(part: Library.Component, name: String)] = []
    for x in all where x.way.starts(with: way) { if x.way.count > way.count { let f = x.way[way.count]; if count[f] == nil { order.append(f) }; count[f, default: 0] += 1 } else { own.append((x.part, x.name)) } }
    return (order.map { Folder(name: $0, count: count[$0]!) }, own) }
  /// The group a component is in. nil when it isn't among them.
  public func way(of node: Int) -> [String]? { all.first { $0.part.node == node }?.way }
  /// Those whose name has all of these words, wherever they are.
  public func found(_ words: [String]) -> [(part: Library.Component, place: String)] {
    all.filter { x in words.allSatisfy { x.part.name.localizedCaseInsensitiveContains($0) } }.map { ($0.part, $0.way.joined(separator: " / ")) } }
}

extension Scene {
  // MARK: Dragging properties and values to another place
  /// Moves a property to a place in the list, not counting the variant properties, which always come first.
  public func moveProperty(_ n: Node, _ id: GUID, to: Int) throws -> Step { try walk(mainProperties(n).firstIndex { $0.id == id }, to) { try moveProperty(n, id, by: $0) } }
  public func moveAxis(_ n: Node, _ axis: String, to: Int) throws -> Step { try walk(variantGrid(n).firstIndex { $0.name == axis }, to) { try moveAxis(n, axis, by: $0) } }
  public func moveValue(_ n: Node, _ axis: String, _ value: String, to: Int) throws -> Step { try walk(variantGrid(n).first { $0.name == axis }?.values.firstIndex(of: value), to) { try moveValue(n, axis, value, by: $0) } }
  /// One place at a time, so that all between keep their order.
  private func walk(_ from: Int?, _ to: Int, _ one: (Int) throws -> Step) throws -> Step { guard let from, from != to else { return Step() }; return try recorded { for _ in 0..<abs(to - from) { _ = try one(to > from ? 1 : -1) } } }

  // MARK: New ones, with a name and a value
  /// What the window for a new property starts with.
  public func freePropertyName(_ n: Node, _ name: String) -> String {
    let used = Set(mainProperties(n).map(\.name) + variantGrid(n).map(\.name)); guard used.contains(name) else { return name }; var k = 2; while used.contains("\(name) \(k)") { k += 1 }; return "\(name) \(k)" }
  /// A variant property with the value every variant has at first.
  public func addAxis(_ n: Node, _ name: String, value: String) throws -> Step {
    try recorded { var n = n
      // The first one turns a single component into a set, with a property of its own that gets this name.
      if n.p.type == "SYMBOL", n.parent.map(isVariantSet) != true { n = try gather([n]).1; if let a = variantGrid(n).first, a.name != name { _ = try renameAxis(n, a.name, to: name) } } else { _ = try addAxis(n, name) }
      if let a = variantGrid(n).first(where: { $0.name == name }), let v = a.values.first, a.values.count == 1, v != value { _ = try renameValue(n, name, v, to: value) } } }
  /// Makes a property out of what a layer shows, under this name, and gives it another value where one was chosen.
  public func makeProperty(_ n: Node, _ field: LinkField, name: String, value: Value?) throws -> Step {
    guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { throw Refusal(message: "A property needs a name") }
    return try recorded { let id = try makeProperty(n, field, name: name).1; if let value, let p = mainProperties(n).first(where: { $0.id == id }), p.value != value { _ = try setStandard(n, id, value) } } }
}
