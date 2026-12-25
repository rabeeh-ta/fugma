import Foundation

/// For the tests.
extension Scene {
  /// A field of a layer as it is written.
  public func checkField(_ n: Node, _ name: String) throws -> Data? { try own(n.index)[name] }
  /// Takes the profile away, as in files from before there were any.
  public func checkWithoutProfile() throws { guard let i = sheet else { return }; doc.edits[i] = try rewrite("NodeChange", doc.bytes(i), ["documentColorProfile": nil]); profileKnown = nil }
  /// Reads records from their first byte to the last. Throws when one can't be read.
  public func checkEverything(_ l: [Int]) throws -> Int { var n = 0; for i in l { let d = doc.bytes(i); guard !d.isEmpty else { continue }; _ = try fields("NodeChange", d); n += 1 }; return n }
}
