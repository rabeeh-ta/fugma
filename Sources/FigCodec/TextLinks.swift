import Foundation
import CoreGraphics

/// Where a link in a text goes: to an address, or to a page or layer of the same file. https://help.figma.com/hc/en-us/articles/360045942953
public enum LinkGoal: Equatable { case web(String), layer(GUID) }
/// Linked words of a text, in the layer's own coordinates.
public struct LinkSpot: Equatable { public let box: CGRect, goal: LinkGoal }

extension Scene {
  public func goal(_ link: Data) -> LinkGoal? {
    guard let f = try? fields("Hyperlink", link) else { return nil }
    if let u = f["url"], let t = try? read(u, { try $0.string() }), !t.isEmpty { return .web(t) }
    return f["guid"].flatMap { d in try? read(d) { try $0.guid() } }.map { .layer($0) } }
  /// The link of some letters. nil without one.
  public func goal(of s: TextStyle) -> LinkGoal? { s.link.flatMap { goal($0) } }
  func link(to g: LinkGoal) throws -> Data {
    switch g { case .web(let u): var w = Writer(); w.string(u); return try rewrite("Hyperlink", Data([0]), ["url": w.d])
    case .layer(let id): return try rewrite("Hyperlink", Data([0]), ["guid": encoded(guid: id)]) } }
  /// The linked words of a text, as they were laid out last.
  public func linkSpots(_ n: Node) -> [LinkSpot] {
    guard n.p.type == "TEXT", let f = try? merged(n), let d = f["derivedTextData"], let all = try? fields("DerivedTextData", d)["hyperlinkBoxes"], let l = try? items("HyperlinkBox", all) else { return [] }
    return l.compactMap { b in guard let g = goal(boxed: b), let r = try? fields("HyperlinkBox", b)["bounds"], let v = try? read(r, { r in CGRect(x: try r.float(), y: try r.float(), width: try r.float(), height: try r.float()) }) else { return nil }; return LinkSpot(box: v, goal: g) } }
  private func goal(boxed b: Data) -> LinkGoal? {
    guard let f = try? fields("HyperlinkBox", b) else { return nil }; if let u = f["url"], let t = try? read(u, { try $0.string() }), !t.isEmpty { return .web(t) }
    return f["guid"].flatMap { d in try? read(d) { try $0.guid() } }.map { .layer($0) } }
  public func linkSpots(_ l: TextLayout) -> [LinkSpot] { l.links.compactMap { k in goal(k.link).map { LinkSpot(box: k.rect, goal: $0) } } }
  /// What a link inside the file is called: the name of its page or layer. nil when that is gone.
  public func called(_ g: LinkGoal) -> String? {
    switch g { case .web(let u): return u
    case .layer(let id): guard let i = byGUID[id], !isGone(i), pages.contains(i) || climb(i) != nil else { return nil }; return title(i) } }
}

extension TextLayout { public var hasLinks: Bool { !links.isEmpty } }
extension Engine {
  /// Does something with the document if nobody else has it just now. nil instead of waiting.
  public func quick<T>(_ f: () -> T) -> T? { guard access.try() else { return nil }; defer { access.unlock() }; return f() }
}
extension LinkGoal: ExpressibleByStringLiteral { public init(stringLiteral s: String) { self = .web(s) } }
