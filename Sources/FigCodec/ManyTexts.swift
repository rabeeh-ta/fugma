import Foundation

/// The same words for several texts at once. https://help.figma.com/hc/en-us/articles/21635177948567
extension TextModel {
  /// Takes over the words of another text. Letters that are the same at the beginning and at the end keep their look; what is new looks like what it replaces.
  public mutating func take(wordsOf o: TextModel) {
    guard chars != o.chars else { return }; let a = chars, b = o.chars, most = min(a.count, b.count)
    var head = 0; while head < most, a[head] == b[head] { head += 1 }
    var tail = 0; while tail < most - head, a[a.count - 1 - tail] == b[b.count - 1 - tail] { tail += 1 }
    let r = head..<(a.count - tail), id = ids.isEmpty ? 0 : !r.isEmpty ? ids[r.lowerBound] : ids[max(0, r.lowerBound - 1)]
    var s = String.UnicodeScalarView(); s.append(contentsOf: b[head..<(b.count - tail)]); replace(r, with: String(s), style: id) }
}

extension Scene {
  /// Writes several changed texts as one step. A copy that has the new words already, because its main component was among them, is left alone.
  public func changeTexts(_ l: [(node: Node, model: TextModel)]) throws -> Step {
    var seen = Set<ObjectIdentifier>(); let up = l.compactMap(\.node.parent).filter { seen.insert(ObjectIdentifier($0)).inserted }
    return try step { s in watch(up, s)
      for (n, m) in l.filter({ !$0.node.insideInstance }) + l.filter({ $0.node.insideInstance }) {
        if n.insideInstance, let now = try? textModel(n), now.same(as: m) { continue }; note(n, s); try write(n, m) }
      try refit(up, s) } }
}
