import Foundation

/// Checks of what can't be reached from outside: fields that another program wrote beside ours.
extension Scene {
  /// Other programs' notes on the same layer, and links that Figma itself writes down.
  public func checkDevLinks(on n: Node, _ a: Archive) throws -> [(String, Bool)] {
    var out: [(String, Bool)] = []; func written(_ id: String, _ key: String, _ v: String) throws -> Data { try rewrite("PluginData", Data([0]), ["pluginID": encoded(text: id), "key": encoded(text: key), "value": encoded(text: v)]) }
    let theirs = [try written("1234567890", "dev resources", "[]"), try written("fugma", "something else", "x")], was = devLinks(n); func notes() throws -> [Data] { try items("PluginData", own(n.index)["pluginData"]) }
    let first = try step { s in note(n, s); try patch(n.index, ["pluginData": encoded(list: [theirs[0]] + notes() + [theirs[1]])]) }; out.append(("notes of others are no links", devLinks(n) == was))
    let more = try add(devLink: "https://example.com/beside", to: n), now = try notes(); out.append(("theirs stay as they are, where they were", Array(now.prefix(2)) == theirs && now.count == 3))
    for l in devLinks(n) where l.home == .here { _ = try remove(devLink: l.url, from: n) }; try out.append(("and when the last link is gone", notes() == theirs)); _ = more
    // Damaged and hostile values are read without harm.
    for v in ["", "{", "[1,2]", "[{\"url\":5}]", "{\"url\":\"https://a.b\"}", "[{\"url\":\"\"}]"] { let s = try step { s in note(n, s); try patch(n.index, ["pluginData": encoded(list: [written("fugma", "dev resources", v)])]) }; out.append(("nothing from \(v)", devLinks(n).filter { $0.home == .here }.isEmpty)); _ = revert(s, a) }
    let bad = try step { s in note(n, s); try patch(n.index, ["pluginData": encoded(list: [written("fugma", "dev resources", "[{\"url\":\"javascript:alert(1)\",\"name\":\"Click\"}]")])]) }; out.append(("shown, but leads nowhere", devLinks(n).first.map { $0.title == "Click" && $0.page == nil } == true)); _ = revert(bad, a)
    if knows("NodeChange", "developerRelatedLinks") {
      let d = try rewrite("DeveloperRelatedLink", Data([0]), ["linkName": encoded(text: "Theirs"), "linkUrl": encoded(text: "https://example.com/theirs")]), s = try step { s in note(n, s); try patch(n.index, ["developerRelatedLinks": encoded(list: [d])]) }
      out.append(("a link of the file's own kind", devLinks(n).first.map { $0.title == "Theirs" && $0.fixed && $0.page != nil } == true)); let k = try add(devLink: "https://example.com/ours", to: n); try out.append(("it stays beside ours", own(n.index)["developerRelatedLinks"] == encoded(list: [d]) && devLinks(n).filter { $0.home == .here }.count == 2)); _ = revert(k, a); _ = revert(s, a) }
    _ = revert(first, a); return out }

  /// Categories somebody made themselves, written down as the schema describes them. No design at hand has one.
  public func plantCategory(_ name: String, tint: Int) throws -> (Step, GUID) {
    let g = fresh(), e = doc.schema.index["AnnotationCategoryColor"]!, own = try rewrite("AnnotationCategoryCustom", Data([0]), ["color": encoded(doc.schema.defs[e].fields.first { $0.name == Self.categoryColors[tint].uppercased() }!.id), "label": encoded(text: name)])
    return (try recorded { if try categoryRecords() == nil { try adoptUsual() }; try write(categories: (categoryRecords() ?? []) + [rewrite("AnnotationCategory", Data([0]), ["id": encoded(guid: g), "custom": own])]) }, g) }
  /// The bytes of each category, to see that one nobody touched stays as it was.
  public var categoryBytes: [Data] { (((try? categoryRecords()) ?? nil) ?? []) }
}
extension DesignPair {
  /// The new places of layers that moved among the others, from the old places in their new order.
  public static func moved(_ old: [Int]) -> [Int] { strays(old.enumerated().map { ($1, $0) }).sorted() }
}
