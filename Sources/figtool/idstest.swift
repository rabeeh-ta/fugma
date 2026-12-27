import Foundation
import CoreGraphics
import FigCodec

/// figtool folder idstest : what isn't a layer has ids too, and new ones differ from those a saved and reopened file has already.
func idsTest(_ dir: URL) throws -> Bool {
  let b = try LayoutBench(dir, "ids"), s = b.s; let second = dir.appendingPathComponent("ids-2.fig"), third = dir.appendingPathComponent("ids-3.fig"); defer { for x in [second, third] { try? FileManager.default.removeItem(at: x) } }
  let f = try b.box("Card", 200, 100, "FRAME"); _ = try s.makeComponent([f]); let table = try b.frame("Table", 300, 200, x: 400, way: 3, [try b.box("Cell", 20, 20)])
  let (_, set) = try s.modes.addSet("Theme", modes: ["Light"]); try s.export(from: b.g.archive, to: b.v)
  /// Opens a file, does something, keeps it under another name and gives back what came out.
  func session<T>(_ from: URL, _ to: URL, _ f: (Scene, Node) throws -> T) throws -> T {
    let e = try Engine(from); defer { e.stop() }; let q = try e.scene.page(0); e.scene.shown = q; let out = try f(e.scene, q); try e.scene.export(from: e.archive, to: to); return out }
  func card(_ q: Node) -> Node { q.children.first { $0.p.name == "Card" }! }
  func grid(_ q: Node) -> Node { q.children.first { $0.p.name == "Table" }! }
  // Only properties, a track and a mode are made in this session: no layer remembers its number
  let one = try session(b.v, second) { s, q -> (GUID, GUID) in _ = try s.addTrack(rows: false, at: 0, of: grid(q)); return (try s.addProperty(card(q), "First", .bool(true)).1, try s.modes.addMode("Dark", to: set).1) }
  let two = try session(second, third) { s, q -> (GUID, GUID, [String]) in
    _ = try s.addTrack(rows: false, at: 0, of: grid(q)); let id = try s.addProperty(card(q), "Second", .bool(true)).1, mode = try s.modes.addMode("Dim", to: set).1, words = try s.addProperty(card(q), "Words", .text("Hello")).1
    _ = try s.renameProperty(card(q), id, to: "Other"); let names = s.mainProperties(card(q)).map(\.name); b.check("the third is one of its own", Set([one.0, id, words]).count == 3); return (id, mode, names) }
  b.check("properties of two sessions differ", one.0 != two.0, "\(one.0) \(two.0)"); b.check("modes too", one.1 != two.1); b.check("renaming one renames one", two.2 == ["First", "Other", "Words"], "\(two.2)")
  _ = try session(third, b.v) { s, q in let l = s.mainProperties(card(q)), t = grid(q).gridColumns.map(\.id), m = s.modes.modes(of: set).map(\.id)
    b.check("each id once", Set(l.map(\.id)).count == 3 && l.count == 3, "\(l.map(\.id))"); b.check("tracks", Set(t).count == t.count && t.count >= 3, "\(t)"); b.check("modes", Set(m).count == 3, "\(m)")
    _ = try s.deleteProperty(card(q), two.0); b.check("deleting one deletes one", s.mainProperties(card(q)).map(\.name) == ["First", "Words"], "\(s.mainProperties(card(q)).map(\.name))")
    let n = try s.create("FRAME", name: "New", in: q, frame: CGRect(x: 900, y: 0, width: 10, height: 10)); b.check("and a layer has a number nobody has", !s.idNumbers().contains(Int(s.guid(of: n.index) >> 32))) }
  // The same with work that was not saved and comes back
  SavedWork.folder = dir.appendingPathComponent("ids-work"); defer { try? FileManager.default.removeItem(at: SavedWork.folder) }; let e = try Engine(third), q = try e.scene.page(0); var kept: SavedWork? = SavedWork(third.resolvingSymlinksInPath(), e.archive)
  let last = try e.scene.addProperty(card(q), "Not saved", .bool(false)).1; _ = try kept!.save(e.scene.doc.changes, images: [:]); kept = nil; e.stop()
  let z = try Archive(third.resolvingSymlinksInPath()), r = try Scene(FigDocument(canvas: z.view("canvas.fig")!)); if let w = SavedWork.find(third.resolvingSymlinksInPath(), z).first { try r.restore(w, z); let p = try r.page(0), more = try r.addProperty(card(p), "After", .bool(true)).1
    b.check("after coming back", more != last && Set(r.mainProperties(card(p)).map(\.id)).count == r.mainProperties(card(p)).count, "\(last) \(more)"); withExtendedLifetime(p) {} } else { b.check("unsaved work found", false) }
  // Asked again, by several scenes, and before it was looked for
  let g2 = try Engine(third), twin = Engine(beside: g2); let l1 = g2.scene.idNumbers(), l2 = twin.scene.idNumbers(), l3 = g2.scene.idNumbers(); b.check("the same each time", l1 == l2 && l2 == l3 && l1.count > 1, "\(l1.count)")
  let t1 = try twin.scene.create("FRAME", name: "T", in: twin.scene.page(0), frame: CGRect(x: 0, y: 900, width: 10, height: 10)), t2 = try g2.scene.create("FRAME", name: "T", in: g2.scene.page(0), frame: CGRect(x: 0, y: 900, width: 10, height: 10)); b.check("both can make layers", t1.p.name == "T" && t2.p.name == "T"); twin.stop(); g2.stop()
  _ = table; return b.end("idstest") }
