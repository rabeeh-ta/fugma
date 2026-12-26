import Foundation
import CoreGraphics

/// Text on a path for tests. No file with one was at hand, so this is put together from the schema: a layer of its own type with words, letters that each have a place and a turn, the line they stand on, and where on it they start.
extension Scene {
  /// Turns a text into one that runs around a circle, the way it could lie in a file.
  public func onPathForTests(_ n: Node, radius r: CGFloat) throws {
    let f = try fields("NodeChange", doc.bytes(n.index)); guard let t = f["textData"], let key = ["textData", "derivedTextData"].first(where: { k in (try? f[k].flatMap { try fields(k == "textData" ? "TextData" : "DerivedTextData", $0)["glyphs"] }) ?? nil != nil }) else { throw Refusal(message: "No letters") }
    let kind = key == "textData" ? "TextData" : "DerivedTextData", own = try fields(kind, f[key]!); var l = try items("Glyph", own["glyphs"])
    for i in l.indices { let a = CGFloat(i) / CGFloat(max(l.count, 1)) * 2 * .pi - .pi / 2; l[i] = try rewrite("Glyph", l[i], ["position": encoded(r + cos(a) * r, r + sin(a) * r), "rotation": encoded(a + .pi / 2)]) }
    var q = Shape(); q.net = Network(CGPath(ellipseIn: CGRect(x: 0, y: 0, width: 2 * r, height: 2 * r), transform: nil)); let line = try pointFields(Settled(q), .identity); var ch: [String: Data?] = ["type": encoded(try typeID("TEXT_PATH")), "vectorData": line["vectorData"] ?? nil, "size": encoded(2 * r, 2 * r), "textPathStart": try rewrite("TextPathStart", Data([0]), ["tValue": encoded(0.25), "forward": Data([1])])]
    ch[key] = try rewrite(kind, f[key]!, ["glyphs": encoded(list: l), "decorations": nil]); _ = t; try patch(n.index, ch); setHeadType(n.index, try typeID("TEXT_PATH")); n.p = try load(n.index); n.dirty() }
  /// Its words, its letters, its line and its start, as they stand in the file.
  public func pathWordsForTests(_ n: Node) -> [Data] { guard let f = try? fields("NodeChange", doc.bytes(n.index)) else { return [] }; return ["type", "textData", "derivedTextData", "vectorData", "textPathStart", "size", "styleIdForText"].map { f[$0] ?? Data() } + Self.textFields.map { f[$0] ?? Data() } }
  /// Whether its name follows the words, as it does until somebody types another one. `on` sets that.
  public func namedAfterItself(_ n: Node, _ on: Bool? = nil) throws -> Bool { if let on { try patch(n.index, ["autoRename": Data([on ? 1 : 0])]); n.p = try load(n.index) }; return try own(n.index)["autoRename"] == Data([1]) }
  public func recordForTests(_ n: Node) -> Data { doc.bytes(n.index) }
  /// What a copy's component is part of, and how many links and properties there are.
  public func mainForTests(_ n: Node) -> String { guard let m = component(of: n) else { return "no component" }; let up = parent(m); return "in a \(up.map { (try? isSet($0)) == true } == true ? "set" : "page"), links \((try? family(m).reduce(0) { try $0 + (load($1).refs?.count ?? 0) }) ?? -1), properties \((try? items("ComponentPropDef", own(m)["componentPropDefs"]).count) ?? -1)" }
  public func guidForTests(_ i: Int) -> GUID { guid(of: i) }
}
