import Foundation
import FigCodec

/// Compares two files record by record, byte for byte, and the other parts of the archive with them.
func compare(_ one: String, _ two: String) throws {
  func open(_ p: String) throws -> (Archive, FigDocument, Scene) { let z = try Archive(URL(fileURLWithPath: p)); guard let c = try z.view("canvas.fig") else { throw FigError.truncated }; let d = try FigDocument(canvas: c); return (z, d, try Scene(d)) }
  let (za, da, sa) = try open(one), (zb, db, sb) = try open(two)
  var at: [GUID: Int] = [:]; for i in 0..<db.nodes.count { at[sb.guid(of: i)] = i }
  func say(_ s: Scene, _ i: Int) -> String { "\(Scene.name(s.guid(of: i))) \(s.kind(i)) \"\(s.title(i))\"" }
  let every = Set(da.schema.defs[da.schema.index["NodeChange"]!].fields.map(\.name)); var same = 0, changed: [String] = [], gone: [String] = []
  for i in 0..<da.nodes.count {
    guard let j = at.removeValue(forKey: sa.guid(of: i)) else { gone.append(say(sa, i)); continue }
    if da.message[da.nodes[i]].elementsEqual(db.message[db.nodes[j]]) { same += 1; continue }
    let x = (try? sa.fields(i, every)) ?? [:], y = (try? sb.fields(j, every)) ?? [:]
    changed.append(say(sb, j) + "  " + Set(x.keys).union(y.keys).filter { !NSObject.equal(x[$0], y[$0]) }.sorted().joined(separator: ", ")) }
  let parts = Set(za.entries.keys).union(zb.entries.keys).filter { $0 != "canvas.fig" }, other = try parts.filter { try za.read($0) != zb.read($0) }
  print("same \(same), changed \(changed.count), added \(at.count), removed \(gone.count); other parts: \(parts.count), different: \(other.sorted())")
  changed.sorted().forEach { print("changed", $0) }; at.values.sorted().forEach { print("added", say(sb, $0)) }; gone.forEach { print("removed", $0) }
}
private extension NSObject { static func equal(_ a: Any?, _ b: Any?) -> Bool { (a as? NSObject) == (b as? NSObject) } }
