import Foundation

extension LastView {
  /// Every version of every file leaves a small picture of how it was last seen. Only the newest are of use, so the others go.
  static func tidy(keep: Int = 80) {
    guard let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("Tern"), let all = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
    var sets: [String: (last: Date, files: [URL])] = [:]
    for u in all where ["png", "json"].contains(u.pathExtension) { let n = u.deletingPathExtension().lastPathComponent; guard n.count == 24, n.allSatisfy(\.isHexDigit) else { continue }     // nothing but what `base` names
      let d = (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast, was = sets[n]; sets[n] = (max(was?.last ?? .distantPast, d), (was?.files ?? []) + [u]) }
    for s in sets.values.sorted(by: { $0.last > $1.last }).dropFirst(keep) { s.files.forEach { try? FileManager.default.removeItem(at: $0) } } }
}
