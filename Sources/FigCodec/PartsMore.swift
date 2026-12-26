import Foundation
import CoreGraphics

/// One instance in a main component that has settings of its own. In a set, the instances of one name that show the same component are one, whichever variants they are in.
public struct NestedPart { public let name: String, component: String, nodes: [Node], shown: Bool }

/// More of what the panel tells about components: which instances inside show their settings outside, what is written about a component, and which layers a setting is about.
extension Scene {
  /// The instances in a component, or in the variants of a set, whose settings could stand beside those of the component.
  /// "The option to expose nested instances is available only if a main component already has an exposed nested instance, or contains nested instances with component properties": https://help.figma.com/hc/en-us/articles/5579474826519
  public func nestedParts(_ n: Node) -> [NestedPart] {
    let mains = isVariantSet(n) ? n.children.filter { $0.p.type == "SYMBOL" } : n.p.type == "SYMBOL" && !n.insideInstance ? [n] : []; var order: [String] = [], all: [String: [Node]] = [:]; guard knows("NodeChange", "propsAreBubbled") else { return [] }
    func go(_ p: Node) { for k in p.children { if k.p.type == "INSTANCE" { guard shows(k) || !properties(k).isEmpty || !variantAxes(k).isEmpty else { continue }; let id = (k.p.name ?? "") + "\n" + (component(of: k).map(componentName) ?? ""); if all[id] == nil { order.append(id) }; all[id, default: []].append(k) } else if k.hasChildren { go(k) } } }
    mains.forEach(go); return order.map { id in let l = all[id]!; return NestedPart(name: l[0].p.name ?? "", component: component(of: l[0]).map(componentName) ?? "", nodes: l, shown: l.contains(where: shows)) } }
  public func expose(_ l: [Node], _ on: Bool) throws -> Step { try recorded { for n in l where shows(n) != on { _ = try expose(n, on) } } }

  /// What the maker of the component wrote about it: a variant's own words, or else those of its set. nil when there is nothing.
  public func documentation(_ n: Node) -> (note: String, link: String)? {
    guard let i = n.p.type == "INSTANCE" ? component(of: n) : n.p.type == "SYMBOL" || isVariantSet(n) ? n.index : nil else { return nil }
    func said(_ i: Int) -> (note: String, link: String)? {
      guard let f = try? own(i) else { return nil }; let note = (try? f["symbolDescription"].map { try read($0) { try $0.string() } }) ?? nil ?? "", link = (try? items("SymbolLink", f["symbolLinks"]).first.flatMap { try fields("SymbolLink", $0)["uri"] }.map { try read($0) { try $0.string() } }) ?? nil ?? ""
      return note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && link.isEmpty ? nil : (note, link) }
    return said(i) ?? setOf(i).flatMap(said) }

  /// The layers of an instance that a property of it decides something about.
  public func layers(under id: GUID, in n: Node) -> [Node] { below(n).filter { k in k.nearest === n && k.p.refs?.contains { $0.def == id } == true } }

  /// The interactions an instance has from the variant it shows. The others are its own.
  public func givenInteractions(_ n: Node) -> Set<Data> { guard n.p.type == "INSTANCE", let i = component(of: n), let l = try? items("PrototypeInteraction", own(i)["prototypeInteractions"]) else { return [] }; return Set(l.compactMap { try? linkID($0) }) }
}
