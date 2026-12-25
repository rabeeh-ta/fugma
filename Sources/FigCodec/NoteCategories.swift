import Foundation

/// Changes to what notes can be filed under. The list belongs to the file, so one name and color holds for every note in it.
extension Scene {
  public static let categoryColors = ["Yellow", "Orange", "Red", "Pink", "Violet", "Blue", "Teal", "Green"]
  public enum CategoryChange { case add(String, tint: Int), name(NoteCategory, String), tint(NoteCategory, Int), remove(NoteCategory) }
  /// The list as it is written down. nil in a file that never had one.
  func categoryRecords() throws -> [Data]? { try own(0)["annotationCategories"].map { try items("AnnotationCategory", fields("AnnotationCategories", $0)["items"]) } }
  /// How a category somebody made themselves is written down. No design at hand shows that, so it is learned from the file itself, once it holds one.
  private func pattern() -> Data? { (try? categoryRecords())?.first { ((try? fields("AnnotationCategory", $0))?["custom"]) != nil } }
  public var canAddCategories: Bool { pattern() != nil }
  /// Why the name or the color of one can't be changed, or nil. Any can be deleted.
  public func categoryRefusal(_ c: NoteCategory, color: Bool = false) -> String? {
    c.preset != nil ? "The usual categories can be deleted, but not changed yet" : color && c.color != nil ? "This color was chosen elsewhere and can’t be changed here" : nil }

  public func change(categories c: CategoryChange) throws -> Step {
    func words(_ s: String) throws -> String { let t = s.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces); guard !t.isEmpty else { throw Refusal(message: "A category needs a name") }; return String(t.prefix(200)) }
    func shade(_ i: Int) throws -> Data {
      guard Self.categoryColors.indices.contains(i), let e = doc.schema.index["AnnotationCategoryColor"], let f = doc.schema.defs[e].fields.first(where: { $0.name == Self.categoryColors[i].uppercased() }) else { throw Refusal(message: "This file has no such color for categories") }; return encoded(f.id) }
    /// Another name or color in a category that is there, everything else as it was.
    func other(_ d: Data, _ ch: [String: Data?]) throws -> Data { guard let own = try fields("AnnotationCategory", d)["custom"] else { throw Refusal(message: "The usual categories can be deleted, but not changed yet") }; return try rewrite("AnnotationCategory", d, ["custom": rewrite("AnnotationCategoryCustom", own, ch)]) }
    if case .name(let k, _) = c, let r = categoryRefusal(k) { throw Refusal(message: r) }; if case .tint(let k, _) = c, let r = categoryRefusal(k, color: true) { throw Refusal(message: r) }
    return try recorded {
      if try categoryRecords() == nil { try adoptUsual() }; var l = try categoryRecords() ?? []
      func at(_ k: NoteCategory) throws -> Int { guard let i = l.firstIndex(where: { d in guard let x = category(d) else { return false }; return k.id == nil ? x.preset == k.preset && k.preset != nil : x.id == k.id }) else { throw Refusal(message: "That category isn’t there any more") }; return i }
      switch c {
      case .add(let s, let i): guard let p = pattern() else { throw Refusal(message: "Categories of your own can’t be added to this file yet") }
        l.append(try rewrite("AnnotationCategory", other(p, ["label": encoded(text: words(s)), "color": shade(i), "customColor": nil as Data?]), ["id": encoded(guid: fresh())]))
      case .name(let k, let s): let i = try at(k); l[i] = try other(l[i], ["label": encoded(text: words(s))])
      case .tint(let k, let t): let i = try at(k); l[i] = try other(l[i], ["color": shade(t)])
      // Its notes stay as they are and count as having none.
      case .remove(let k): l.remove(at: try at(k)) }
      try write(categories: l) } }

  func write(categories l: [Data]) throws { guard let was = try own(0)["annotationCategories"] else { return }; let d = try rewrite("AnnotationCategories", was, ["items": encoded(list: l)]); if d != was { try patch(0, ["annotationCategories": d]) } }

  /// The category that means the same as one from another file: the same name and color. One the file doesn't have yet is added.
  func settle(category d: Data) throws -> GUID {
    guard let k = category(d) else { throw Refusal(message: "That couldn't be read") }; if try categoryRecords() == nil { try adoptUsual() }
    let l = try categoryRecords() ?? []; for x in l { if let c = category(x), c.name == k.name, c.tint == k.tint, c.color == k.color, let g = c.id { return g } }
    let g = fresh(); try write(categories: l + [rewrite("AnnotationCategory", d, ["id": encoded(guid: g)])]); return g }
}
