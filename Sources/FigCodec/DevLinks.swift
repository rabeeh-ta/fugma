import Foundation

/// A link for developers on a layer: its code, a task, a page to read.
public struct DevLink: Equatable, Sendable {
  public enum Home: Sendable { case here, main, set }
  public let name: String, url: String
  /// Whether it is on the layer itself, or comes with the component it is a copy of.
  public let home: Home
  /// Written by another program in a way that is only read here.
  public let fixed: Bool
  /// Where it leads, when that is a page on the web. Nothing else is ever opened: links come with files from anyone.
  public var page: URL? { DevLink.page(url, plain: false) }
  /// What it is called: its name, or the address without what every address begins with.
  public var title: String { if !name.isEmpty { return name }; guard let p = page, let h = p.host() else { return url }; let t = (h.hasPrefix("www.") ? String(h.dropFirst(4)) : h) + p.path(percentEncoded: false); return t.hasSuffix("/") ? String(t.dropLast()) : t }
  static let most = 100, long = 4000
  /// An address someone typed or pasted. `plain`: "example.com" is fine too.
  public static func page(_ s: String, plain: Bool = true) -> URL? {
    let t = s.trimmingCharacters(in: .whitespacesAndNewlines); guard !t.isEmpty, t.count <= long, !t.contains(where: { $0.isWhitespace || $0.isNewline }) else { return nil }
    let bare = !t.contains("://") && t.range(of: "^[a-zA-Z][a-zA-Z0-9+.-]*:(?![0-9])", options: .regularExpression) == nil; if bare, !plain { return nil }
    guard let u = URL(string: bare ? "https://" + t : t), ["http", "https"].contains(u.scheme?.lowercased() ?? ""), let h = u.host(), !h.isEmpty, !bare || h.contains(".") || h == "localhost" else { return nil }; return u }
}

extension Scene {
  private static let owner = "fugma", title = "dev resources"
  private func words(_ m: String, _ d: Data, _ k: [String]) -> [String]? { guard let f = try? fields(m, d) else { return nil }; return k.map { k in f[k].flatMap { try? read($0) { try $0.string() } } ?? "" } }
  private func isOurs(_ d: Data) -> Bool { words("PluginData", d, ["pluginID", "key"]) == [Self.owner, Self.title] }
  /// The links written down on one record.
  private func links(_ i: Int, _ home: DevLink.Home) -> [DevLink] {
    guard let f = try? own(i) else { return [] }; var out: [DevLink] = []
    if let d = f["developerRelatedLinks"], let l = try? items("DeveloperRelatedLink", d) { for x in l.prefix(DevLink.most) { if let w = words("DeveloperRelatedLink", x, ["linkName", "linkUrl"]), !w[1].isEmpty { out.append(DevLink(name: w[0], url: String(w[1].prefix(DevLink.long)), home: home, fixed: true)) } } }
    if let d = f["pluginData"], let l = try? items("PluginData", d) { for x in l where isOurs(x) { guard let v = words("PluginData", x, ["value"])?.first, let j = try? JSONSerialization.jsonObject(with: Data(v.utf8)) as? [[String: Any]] else { continue }
      for k in j.prefix(DevLink.most) { if let u = k["url"] as? String, !u.isEmpty { out.append(DevLink(name: String((k["name"] as? String ?? "").prefix(400)), url: String(u.prefix(DevLink.long)), home: home, fixed: false)) } } } }
    return out }
  /// The links of a layer, its own first, then those of the component and the component set it is a copy of.
  public func devLinks(_ n: Node) -> [DevLink] {
    guard n.p.type != "CANVAS" else { return [] }; var out = links(n.index, n.insideInstance ? .main : .here)
    let main = component(of: n) ?? (n.p.type == "SYMBOL" && !n.insideInstance ? n.index : nil)
    if let m = main { if m != n.index { out += links(m, .main) }; if let up = parent(m), (try? isSet(up)) == true { out += links(up, .set) } }
    var seen = Set<String>(); return out.filter { seen.insert($0.url).inserted } }
  public func devLinkRefusal(_ n: Node) -> Refusal? {
    guard n.p.type != "CANVAS" else { return Refusal(message: "Select a layer first") }; guard !n.insideInstance else { return Refusal(message: "Add it to the instance itself, or to the layer in the main component") }
    guard knows("NodeChange", "pluginData") else { return Refusal(message: "This file is too old for that") }; return nil }
  /// Puts a link on a layer.
  public func add(devLink s: String, name: String = "", to n: Node) throws -> Step {
    if let r = devLinkRefusal(n) { throw r }; guard let u = DevLink.page(s) else { throw Refusal(message: "Only links to web pages can be added, such as https://example.com") }
    let now = links(n.index, .here); guard !now.contains(where: { $0.url == u.absoluteString }) else { throw Refusal(message: "This layer has that link already") }; guard now.count < DevLink.most else { throw Refusal(message: "This layer has \(DevLink.most) links already") }
    return try write(now.filter { !$0.fixed } + [DevLink(name: name.trimmingCharacters(in: .whitespacesAndNewlines), url: u.absoluteString, home: .here, fixed: false)], on: n) }
  public func remove(devLink url: String, from n: Node) throws -> Step {
    if let r = devLinkRefusal(n) { throw r }; let now = links(n.index, .here).filter { !$0.fixed }; guard now.contains(where: { $0.url == url }) else { return Step() }; return try write(now.filter { $0.url != url }, on: n) }
  /// The notes of a layer without our links. nil when nothing else was in them.
  func withoutDevLinks(_ d: Data) throws -> Data? { let l = try items("PluginData", d), rest = l.filter { !isOurs($0) }; return rest.count == l.count ? d : rest.isEmpty ? nil : encoded(list: rest) }
  /// Notes of other programs on the same layer stay as they are.
  private func write(_ l: [DevLink], on n: Node) throws -> Step {
    let was = try own(n.index)["pluginData"], text = String(decoding: try JSONSerialization.data(withJSONObject: l.map { $0.name.isEmpty ? ["url": $0.url] : ["name": $0.name, "url": $0.url] }, options: [.sortedKeys, .withoutEscapingSlashes]), as: UTF8.self)
    var notes = try items("PluginData", was); let at = notes.firstIndex(where: isOurs); notes.removeAll(where: isOurs)
    if !l.isEmpty { notes.insert(try rewrite("PluginData", Data([0]), ["pluginID": encoded(text: Self.owner), "key": encoded(text: Self.title), "value": encoded(text: text)]), at: min(at ?? notes.count, notes.count)) }
    return try step { s in note(n, s); try patch(n.index, ["pluginData": notes.isEmpty ? nil as Data? : encoded(list: notes)]) } }
}
