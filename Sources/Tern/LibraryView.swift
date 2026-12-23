import AppKit
import FigCodec

/// Small pictures of components, made only for rows in view and dropped when they scroll away.
final class Thumbs {
  private let engine: Engine, lock = NSLock(), cache = NSCache<NSNumber, CGImage>(); private var wanted = Set<Int>(), asked = Set<Int>(), made = 0
  var arrived: () -> Void = {}
  init(_ e: Engine) { engine = e; cache.countLimit = 160 }
  private func isWanted(_ i: Int) -> Bool { lock.lock(); defer { lock.unlock() }; return wanted.contains(i) }
  func want(_ list: [Int]) {
    lock.lock(); wanted = Set(list); lock.unlock()
    for i in list where cache.object(forKey: i as NSNumber) == nil && asked.insert(i).inserted {
      // Building and drawing wait behind the canvas, and give way to the main thread between layers.
      engine.run(urgent: false) { [weak self, engine] in
        guard let self, self.isWanted(i), let n = try? engine.scene.layer(i), let s = n.p.size, s.width > 0, s.height > 0 else { return self?.done(i, nil) ?? () }
        let r = CGRect(origin: .zero, size: s).applying(n.p.transform ?? .identity)
        engine.tile(n, r, scale: min(88 / max(r.width, r.height), 2), live: { [weak self] in self?.isWanted(i) ?? false }) { [weak self] out in
          switch out { case .draft: break; case .final(let im): self?.done(i, im); case .cancelled: self?.done(i, nil) }
          _ = n }
      }
    }
  }
  private func done(_ i: Int, _ im: CGImage?) {
    if let im { cache.setObject(im, forKey: i as NSNumber); made += 1; if made % 80 == 0 { engine.run(urgent: false) { [engine] in engine.scene.trim() } } }   // forget the records read for them
    DispatchQueue.main.async { self.asked.remove(i); if im != nil { self.arrived() } }
  }
  /// Work queued on the engine was dropped, so it may be asked for again.
  func forget() { asked = [] }
  func picture(_ i: Int) -> CGImage? { cache.object(forKey: i as NSNumber) }
}

/// Everything the library panel shows for one file. Kept with the file's tab.
final class LibraryData { var components: [Library.Component] = [], library = Library(), thumbs: Thumbs?, named = false, ready = false, revision = -1 }

/// Components, and the file's colours, text styles and variables. Click a component to go to it, a value to copy it.
final class LibraryView: NSView {
  enum Mode { case components, styles }
  var mode = Mode.components { didSet { if mode != oldValue { find.value = ""; query = "" }; find.placeholder = mode == .components ? "Find a component" : "Find a colour, style or variable"; show(); box.top() } }
  var data: LibraryData? { didSet { data?.thumbs?.arrived = { [weak self] in self?.box.list.needsDisplay = true }; show() } }
  var pages: [String] = [], go: (Int) -> Void = { _ in }
  /// Dropped somewhere in the window, and put in the middle of the view.
  var drop: ((Int, NSPoint) -> Void)?, insert: (Int) -> Void = { _ in }
  private let find = Field(icon: "magnifyingglass", numeric: false, help: "Find in this list"), box = QuickScroll()
  private enum Line { case head(String, String), part(Library.Component), value(Library.Style, String) }
  private var lines: [Line] = [], query = ""
  override var isFlipped: Bool { true }
  init() {
    super.init(frame: .zero); find.typed = { [weak self] in self?.query = $0; self?.show(); self?.box.top() }
    for v in [find, box] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
    NSLayoutConstraint.activate([find.topAnchor.constraint(equalTo: topAnchor), find.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12), find.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
      box.topAnchor.constraint(equalTo: find.bottomAnchor, constant: 6), box.leadingAnchor.constraint(equalTo: leadingAnchor), box.trailingAnchor.constraint(equalTo: trailingAnchor), box.bottomAnchor.constraint(equalTo: bottomAnchor)])
    let l = box.list; l.make = { [weak self] in self?.row($0) ?? QuickRow() }; l.act = { [weak self] in self?.act($0) }
    l.help = { [weak self] i in guard let self, self.lines.indices.contains(i) else { return nil }; switch self.lines[i] { case .part(let c): return "Go to \(c.name). Drag it onto the page for a copy"; case .value(let s, _): return "Copy \(self.words(s.value))"; case .head: return nil } }
    l.press = { [weak self, weak l] e, i in guard let self, let l, self.lines.indices.contains(i) else { return }; if case .part(let c) = self.lines[i] { self.press(e, c, i, l) { self.act(i) } } else { self.act(i) } }
    l.menuAt = { [weak self, weak l] e, i in guard let self, let l, let i, self.lines.indices.contains(i), case .part(let c) = self.lines[i] else { return }; ContextMenu.show([MenuEntry("Insert a Copy") { [weak self] in self?.insert(c.node) }, MenuEntry("Go to Component") { [weak self] in self?.go(c.node) }], at: e, in: l) }
    l.showing = { [weak self] r in guard let self, let t = self.data?.thumbs else { return }; t.want(r.compactMap { i in if self.lines.indices.contains(i), case .part(let c) = self.lines[i] { return c.picture }; return nil }) }
  }
  required init?(coder: NSCoder) { nil }
  func words(_ v: Library.Value) -> String {
    func hex(_ c: [CGFloat]) -> String { "#" + ColorField.hex(NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: 1)) }
    switch v {
    case .color(let c, let a): return hex(c) + (a < 0.995 ? " \(Field.text(Double(a) * 100))%" : "")
    case .gradient(let s): return s.map(hex).joined(separator: " → ")
    case .text(let f, let st, let size, let line): return "\(f) \(st) \(Field.text(Double(size)))" + (line.isEmpty ? "" : "/\(line)")
    case .effect(let s): return s.isEmpty ? "None" : s
    case .number(let n): return Field.text(n)
    case .string(let s): return s
    case .bool(let b): return b ? "True" : "False"
    case .image: return "Image" }
  }
  private func row(_ i: Int) -> QuickRow {
    guard lines.indices.contains(i) else { return QuickRow() }; let w = FileSearch.split(query)
    switch lines[i] {
    case .head(let a, let b): return QuickRow(title: a, detail: b)
    case .part(let c): return QuickRow(title: c.name, detail: c.variants > 0 ? "\(c.variants) variants" : c.place, words: w, picture: data?.thumbs?.picture(c.picture), card: true)
    case .value(let s, let name):
      var q = QuickRow(title: name, detail: words(s.value), words: w)
      switch s.value { case .color(let c, let a): q.swatch = NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: a); case .gradient(let g): q.swatch = g.first.map { NSColor(srgbRed: $0[0], green: $0[1], blue: $0[2], alpha: 1) }
        case .text: q.icon = "character"; case .effect: q.icon = "square.on.square"; case .number: q.icon = "number"; case .string: q.icon = "text.quote"; case .bool: q.icon = "switch.2"; case .image: q.icon = "photo" }
      return q }
  }
  private func act(_ i: Int) {
    guard lines.indices.contains(i) else { return }
    switch lines[i] { case .part(let c): go(c.node); case .value(let s, _): Share.board.clearContents(); Share.board.setString(words(s.value), forType: .string); box.list.flash(i); case .head: break }
  }
  func show() {
    lines = []; let w = FileSearch.split(query); func ok(_ s: String) -> Bool { w.allSatisfy { s.localizedCaseInsensitiveContains($0) } }
    guard let d = data, mode == .components ? d.named : d.ready else { box.list.empty = "Reading the file…"; box.list.set([]); return }
    var tall: [CGFloat] = []
    if mode == .components {
      let list = d.components.filter { ok($0.name) }; var i = 0
      while i < list.count { var k = i; while k < list.count, list[k].page == list[i].page { k += 1 }; lines.append(.head(pages.indices.contains(list[i].page) ? pages[list[i].page] : "", "\(k - i)")); lines += list[i..<k].map { .part($0) }; i = k }
      box.list.empty = d.components.isEmpty ? "This file has no components." : "No component with that name."
    } else {
      func section(_ t: String, _ l: [Library.Style]) {
        let m = l.filter { ok($0.name) || ok(words($0.value)) }; guard !m.isEmpty else { return }; lines.append(.head(t, "\(m.count)"))
        lines += m.map { .value($0, $0.name.split(separator: "/").suffix(2).map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " / ")) } }
      section("Colours", d.library.colors); section("Text styles", d.library.texts); section("Effects", d.library.effects)
      for v in d.library.variables { section(v.modes > 1 ? "\(v.name) · \(v.mode)" : v.name, v.items) }
      box.list.empty = d.library.colors.isEmpty && d.library.texts.isEmpty && d.library.variables.isEmpty ? "This file has no styles or variables." : "Nothing with that name."
    }
    tall = lines.map { l in switch l { case .head: return 28; case .part: return 52; case .value(let s, _): switch s.value { case .text, .effect, .gradient: return 40; default: return 28 } } }
    // Long values go under the name; short ones sit at the right.
    box.list.below = { [weak self] i in guard let self, self.lines.indices.contains(i) else { return false }; if case .value(let s, _) = self.lines[i] { switch s.value { case .text, .effect, .gradient: return true; default: return false } }; return true }
    box.list.set(lines.map { if case .head = $0 { return .header }; return .item }) { tall[$0] }
  }
}
