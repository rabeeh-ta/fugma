import AppKit
import FigCodec

/// Makes picture and vector files from the selected layers. Sits at the end of the right panel, when editing and when inspecting.
final class ShareOut: NSObject {
  unowned let editor: Editor
  let panel = NSStackView()
  private(set) var specs: [ExportSpec] = [ExportSpec(.png)], stored = false, busy = false, report = ""
  private var stop = false, shown = ""
  init(_ e: Editor) { editor = e; super.init(); panel.orientation = .vertical; panel.alignment = .leading; panel.spacing = 0; panel.isHidden = true }

  /// Shows the settings of the selected layers a moment after they are selected, so selecting never waits for it.
  func fill() {
    Later.run("export", of: editor) { [weak self] in self?.editor.steady("export") { guard let self else { return }
      let e = self.editor; guard e.ready, !e.handover.linking, e.points == nil, let g = e.engine, let n = self.target.first else { self.panel.isHidden = true; e.asides = e.asides.filter { !$0.key.hasPrefix("export") }; if SideWindow.current?.aside.key.hasPrefix("export") == true { e.settle() }; return }
      let l = g.sync { g.scene.exports(n) }; self.stored = !l.isEmpty
      if !l.isEmpty { self.specs = l } else { self.specs = self.last }; if self.panel.isHidden || self.shown != self.state { self.show() } else { self.preview?.renew() } } }
  }
  /// What the section is about: the selected layers, or with nothing selected the page, unless it is empty.
  private var target: [Node] { if editor.canvas.selected != nil { return editor.picked }; guard editor.canvas.shape != "FRAME", editor.complete, let p = editor.canvas.page, p.hasChildren else { return [] }; return [p] }
  private var preview: ExportPreview?
  /// What was used last, for layers without settings of their own.
  private var last: [ExportSpec] {
    get { let l = (Share.store.stringArray(forKey: "exports") ?? []).compactMap { s -> ExportSpec? in let p = s.split(separator: " ", maxSplits: 2); guard p.count > 1, let f = ExportSpec.Format(rawValue: String(p[0])), let v = ExportSpec.Size(String(p[1])) else { return nil }; return ExportSpec(f, v, suffix: p.count > 2 ? String(p[2]) : "") }; return l.isEmpty ? [ExportSpec(.png)] : l }
    set { Share.store.set(newValue.map { s in "\(s.format.rawValue) \(s.size.word)" + (s.suffix.isEmpty ? "" : " " + s.suffix) }, forKey: "exports") }
  }
  private static let sizes: [CGFloat] = [0.5, 0.75, 1, 1.5, 2, 3, 4]
  private func change(_ f: (inout [ExportSpec]) -> Void) { f(&specs); if stored { write(specs) } else { last = specs; show() } }
  /// Settings that stay with the layers are part of the design: one step to undo, and other programs find them in the file.
  private func write(_ l: [ExportSpec]) { editor.focusBoard.writes { editor.act { g in (try g.scene.keep(exports: l, on: target), nil) } }; fill() }
  func keep(_ on: Bool) { write(on ? specs : []) }
  func set(_ l: [ExportSpec]) { change { $0 = l } }
  /// What the controls depend on. Moving through layers with the same settings leaves them as they are.
  private var state: String { "\(specs) \(busy) \(stored) \(target.count) \(target.first?.p.name ?? "") \(target.allSatisfy { ExportSpec.isText($0) }) \(target.first.map { ObjectIdentifier($0).hashValue } ?? 0)" }
  private func show() {
    let at = editor.focused(in: panel); defer { editor.focus(at, in: panel) }; shown = state
    panel.arrangedSubviews.forEach { $0.removeFromSuperview() }; panel.isHidden = false
    editor.asides = editor.asides.filter { !$0.key.hasPrefix("export") }; let many = target.count
    let more = Button("", icon: "plus", .ghost, help: "Add export settings") { [weak self] in guard let self else { return }; if !stored { write([ExportSpec(.png)]); return }; change { l in
      let next: CGFloat = { if case .times(let v)? = l.last?.size { return Self.sizes.first { $0 > v } ?? 1 }; return 1 }(); l.append(ExportSpec(l.last?.format ?? .png, .times(next))) } }
    // Without settings of its own a layer only has the plus. File › Export selection makes files without keeping any.
    let rows: [NSView] = !stored ? [] : specs.enumerated().map { i, s in
      let size = Field("", numeric: false, help: "Scale, or a width such as 512w or a height such as 512h"), kind = Dropdown(help: "File format"), away = Button("", icon: "minus", .ghost, help: "Remove") { [weak self] in self?.change { $0.remove(at: i) } }
      func pick(_ z: ExportSpec.Size) { if z != s.size { change { if $0.indices.contains(i) { $0[i].size = z } } } }
      // SVG and PDF only come in the size of the design. A size from before stays, for when the format changes back.
      size.value = s.format.vector ? "1x" : s.size.word; size.isEnabled = !s.format.vector
      size.commit = { [weak size] t in if let z = ExportSpec.Size(t) { size?.value = z.word; pick(z) } else { size?.value = s.size.word } }
      if !s.format.vector { size.options = { (Self.sizes.map(ExportSpec.Size.times) + [.width(512), .height(512)]).map { z in MenuEntry(z.word, checked: z == s.size) { pick(z) } } } }
      kind.items = ExportSpec.Format.allCases.map(\.rawValue); kind.index = ExportSpec.Format.allCases.firstIndex(of: s.format) ?? 0; kind.pick = { [weak self] k in self?.change { $0[i].format = ExportSpec.Format.allCases[k] } }
      let words = target.allSatisfy { ExportSpec.isText($0) }, page = target.first?.p.type == "CANVAS"
      let set = editor.opener("ellipsis", "Export settings", "export \(i)", "Export") { [weak self] in
        func now(_ f: @escaping (inout ExportSpec) -> Void) { self?.change { if $0.indices.contains(i) { f(&$0[i]) } } }
        let tail = Field("", numeric: false, help: "Added to the file name"); tail.placeholder = "None"; tail.value = s.suffix; tail.commit = { t in if t != s.suffix { now { $0.suffix = t } } }; var l: [NSView] = [Setting("Suffix", tail, wide: 128)]
        func tick(_ t: String, _ on: Bool, _ help: String, _ f: @escaping (inout ExportSpec, Bool) -> Void) { let b = Toggle(t, isOn: on, help: help); b.changed = { v in now { f(&$0, v) } }; l.append(b) }
        if s.format != .svg { let how = Dropdown(help: "How pictures are made larger or smaller"); how.items = ["Detailed", "Basic"]; how.index = s.smooth ?? true ? 0 : 1; how.pick = { k in now { $0.smooth = k == 0 } }; l.append(Setting("Image resampling", how, wide: 96)) }
        let color = Dropdown(help: "What the colors in the file are made for"), kinds: [ExportSpec.Profile] = [.design, .srgb, .p3] + (s.profile == .print ? [.print] : []); color.items = ["Same as file (\(self?.editor.profile.title ?? "sRGB"))", "sRGB", "Display P3"] + (s.profile == .print ? ["CMYK"] : []); color.index = kinds.firstIndex(of: s.profile) ?? 0
        color.pick = { k in now { $0.profile = kinds[k] } }; l.append(Setting("Color profile", color, wide: 128))
        if s.format != .pdf, !page { tick("Ignore overlapping layers", s.alone, "Leaves out other layers that overlap this one") { $0.alone = $1 } }
        if s.format != .pdf, words { tick("Include bounding box", s.box, "As large as the box of the text, not only its letters") { $0.box = $1 } }
        if s.format == .svg { tick("Include “id” attribute", s.ids, "Every part carries the name of its layer") { $0.ids = $1 }
          tick("Outline text", s.outline, "Letters become shapes and look the same everywhere. Without it words stay words, and need their font where the file is opened") { $0.outline = $1 }
          tick("Simplify stroke", s.simple, "Strokes inside or outside become plain shapes. Without it they stay strokes, twice as wide, with a mask that hides half") { $0.simple = $1 } }
        return l }
      for b in [set, away] { b.widthAnchor.constraint(equalToConstant: 24).isActive = true }; let two = Group.pair(size, kind); two.setContentHuggingPriority(.init(1), for: .horizontal)
      let r = NSStackView(views: [two, set, away]); r.distribution = .fill; r.spacing = 4; return r }
    let own = target.first?.p.name ?? "layer", go = Button(busy ? "Exporting…" : many > 1 ? "Export \(many) layers" : "Export " + (own.count > 22 ? own.prefix(21) + "…" : own), .secondary, help: "Save as files") { [weak self] in self?.start() }; go.isEnabled = !busy
    let g = Group("Export", rows + (stored || busy ? [go] : []) + looks(), accessory: more); panel.addArrangedSubview(g); g.widthAnchor.constraint(equalTo: panel.widthAnchor).isActive = true
    if SideWindow.current?.aside.key.hasPrefix("export") == true { editor.settle() }
  }

  /// The row that shows how the file will look. Only for one layer, and it stays open or closed until it is clicked again.
  private func looks() -> [NSView] {
    preview = nil; guard stored, target.count == 1, let n = target.first, let s = specs.first else { return [] }; let open = Share.store.bool(forKey: "exportPreview")
    let b = Button("Preview", icon: open ? "chevron.down" : "chevron.right", .ghost, help: open ? "Hide how the file will look" : "See how the file will look") { [weak self] in Share.store.set(!open, forKey: "exportPreview"); self?.show() }
    b.setAccessibilityExpanded(open); let row = NSStackView(views: [b, NSView()]); row.spacing = 0; guard open else { return [row] }; let v = ExportPreview(editor, n, s); preview = v; v.renew(); return [row, v] }
  /// "Show in exports" under the fills of frames: files made from them can leave the fills out.
  func fillSwitch(_ l: [Node]) -> [NSView] {
    guard let g = editor.engine, g.scene.canHideFill, !l.isEmpty, l.allSatisfy({ ["FRAME", "SYMBOL", "INSTANCE"].contains($0.p.type ?? "") && !$0.isGroup }), l.contains(where: { $0.p.fills?.isEmpty == false }) else { return [] }
    let t = Toggle("Show in exports", isOn: true, help: "Whether files made from this layer have its fill"); func read() -> Bool? { let k = Set(l.map { g.scene.hidesFill($0) }); return k.count == 1 ? !k.first! : nil }
    if let k = g.brief(0.003, { [read()] }) { t.isOn = k[0] } else { Later.run("exportfill", of: editor) { [weak t] in t?.isOn = g.sync { read() } } }
    t.changed = { [weak editor] on in editor?.focusBoard.writes { editor?.act { g in (try g.scene.show(fills: on, inExportsOf: l), nil) } } }; return [t] }

  @objc func start() { start(nil) }
  /// What the name of a file ends with: the suffix, or the size when several files of one format come from the same layer.
  static func tail(_ s: ExportSpec, _ several: Bool) -> String { s.suffix.isEmpty && several && !s.format.vector && s.size != .times(1) ? "@" + s.size.word : s.suffix }
  /// `l`: these layers, each with its own settings, instead of the selected ones.
  /// False when no folder was chosen.
  @discardableResult func start(_ l: [(node: Node, specs: [ExportSpec])]?) -> Bool {
    guard !busy, l != nil || !target.isEmpty, editor.engine != nil else { NSSound.beep(); return false }
    guard let u = folder() else { return false }; run(l, to: u); return true }
  /// Asks where the files go. nil when the person thinks better of it.
  private func folder() -> URL? {
    let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true; p.prompt = "Export Here"; p.message = "Choose a folder for the files"
    if let d = Share.store.string(forKey: "exportFolder") { p.directoryURL = URL(fileURLWithPath: d) }
    guard p.ask() == .OK, let u = p.url else { return nil }; Share.store.set(u.path, forKey: "exportFolder"); return u }
  /// A picture as it was added to the design, untouched. `name` is that of the layer, which may be empty or lead into folders.
  func start(source hash: String, name: String) { guard !busy, editor.engine != nil else { NSSound.beep(); return }; if let u = folder() { run(source: hash, name: name, to: u) } }
  func run(source hash: String, name: String, to folder: URL) {
    guard !busy, let g = editor.engine, let host = editor.root else { return }; busy = true; report = ""
    DispatchQueue.global(qos: .userInitiated).async { [self] in var made: [URL] = [], failed: [String] = []
      do {
        guard let d = try g.archive.read("images/" + hash), !d.isEmpty else { throw Refusal("The picture isn’t in this file") }
        let (folders, first) = ExportSpec.path(name), into = folders.reduce(folder) { $0.appendingPathComponent($1) }, end = fileEnding(of: d).map { "." + $0 } ?? ""; var at = into.appendingPathComponent(first + end), i = 2
        while FileManager.default.fileExists(atPath: at.path) { at = into.appendingPathComponent(first + " \(i)" + end); i += 1 }
        if !folders.isEmpty { try FileManager.default.createDirectory(at: into, withIntermediateDirectories: true) }; try d.write(to: at, options: .atomic); made.append(at)
      } catch { failed.append("\(name): " + ((error as? Refusal)?.message ?? error.localizedDescription)) }
      DispatchQueue.main.async { [self] in busy = false; RunLoop.main.perform { self.done(made, [:], [:], failed, host) } } }
  }
  /// Writes every file on another thread. Files that exist already are kept, and the new one gets a number.
  func run(_ given: [(node: Node, specs: [ExportSpec])]? = nil, to folder: URL) {
    guard !busy, let g = editor.engine, let host = editor.root else { return }
    // Layers that have settings of their own are made with those.
    let main = target.first, l = given ?? g.sync { target.map { n in let own = n === main ? [] : g.scene.exports(n); return (node: n, specs: own.isEmpty ? specs : own) } }; guard !l.isEmpty else { return }
    busy = true; stop = false; report = ""; if given == nil { show() }
    DispatchQueue.global(qos: .userInitiated).async { [self] in
      // Its own painter: tiles on the canvas keep being drawn meanwhile.
      let p = Painter(g.scene, g.archive); var made: [URL] = [], pictures: [String: Int] = [:], different: [String: Int] = [:], failed: [String] = [], used = Set<String>()
      for (n, all) in l { let several = Dictionary(grouping: all.map(\.format)) { $0 }.mapValues(\.count); for s in all { if stop { break }; autoreleasepool {
        let raw = g.sync { n.p.name ?? "" }
        do {
          let e = try g.shared { pause in try p.export(n, s) { _ = pause(); return !self.stop } }
          let (folders, first) = ExportSpec.path(raw, Self.tail(s, several[s.format]! > 1)), into = folders.reduce(folder) { $0.appendingPathComponent($1) }; var stem = first, i = 2
          func at(_ s: String, _ f: ExportSpec) -> URL { into.appendingPathComponent(s + "." + f.format.ending) }
          while used.contains(at(stem, s).path.lowercased()) || FileManager.default.fileExists(atPath: at(stem, s).path) { stem = first + " \(i)"; i += 1 }
          if !folders.isEmpty { try FileManager.default.createDirectory(at: into, withIntermediateDirectories: true) }
          used.insert(at(stem, s).path.lowercased()); try e.data.write(to: at(stem, s), options: .atomic); made.append(at(stem, s))
          pictures.merge(e.pictures) { $0 + $1 }; different.merge(e.different) { $0 + $1 }
        } catch { failed.append("\(raw), \(s.format.vector ? "1x" : s.size.word) \(s.format.rawValue): " + ((error as? ExportProblem)?.message ?? error.localizedDescription)) } } } }
      DispatchQueue.main.async { [self] in busy = false; if !panel.isHidden { show() }
        // Not from inside the main queue: the canvas needs it while the message is up.
        RunLoop.main.perform { self.done(made, pictures, different, failed, host) } } }
  }
  private func done(_ made: [URL], _ pictures: [String: Int], _ different: [String: Int], _ failed: [String], _ host: NSView) {
    func list(_ d: [String: Int]) -> String { d.sorted { $0.key < $1.key }.map { "\($0.value) \($0.key)" + ($0.value == 1 ? "" : "s") }.joined(separator: ", ") }
    let files = made.count == 1 ? "1 file exported" : "\(made.count) files exported"
    report = files + (pictures.isEmpty ? "" : " | as pictures: " + list(pictures)) + (different.isEmpty ? "" : " | different: " + list(different)) + (failed.isEmpty ? "" : " | failed: " + failed.joined(separator: "; "))
    let reveal = { NSWorkspace.shared.activateFileViewerSelecting(made) }
    if failed.isEmpty, pictures.isEmpty, different.isEmpty { Toast.show(files, .done, in: host, action: ("Show in Finder", reveal)); return }
    let a = NSAlert(); a.messageText = made.isEmpty ? "Nothing was exported" : files; var t: [String] = []
    if !pictures.isEmpty { t.append("SVG and PDF can’t describe everything. These parts were saved as pictures inside the file: \(list(pictures)). The rest stays vector.") }
    if !different.isEmpty { t.append("These may look different: \(list(different)).") }
    if !failed.isEmpty { t.append("Not exported:\n" + failed.prefix(6).joined(separator: "\n") + (failed.count > 6 ? "\nand \(failed.count - 6) more" : "")) }
    a.informativeText = t.joined(separator: "\n\n"); a.addButton(withTitle: "OK"); if !made.isEmpty { a.addButton(withTitle: "Show in Finder") }
    if a.ask() == .alertSecondButtonReturn { reveal() }
  }
}

extension ExportSpec { static func isText(_ n: Node) -> Bool { n.p.type == "TEXT" || n.p.type == "TEXT_PATH" } }

/// How a file will look, as wide as the panel. Drawn in the background with a painter of its own.
final class ExportPreview: NSView {
  private unowned let editor: Editor; private let node: Node, spec: ExportSpec; private var picture: CGImage?, turn = 0; private lazy var tall = heightAnchor.constraint(equalToConstant: 120)
  private final class Turn: @unchecked Sendable { var over = false }; private var running: Turn?
  init(_ e: Editor, _ n: Node, _ s: ExportSpec) { editor = e; node = n; spec = s; super.init(frame: .zero); tall.isActive = true; setAccessibilityElement(true); setAccessibilityRole(.image); setAccessibilityLabel("Preview of the export") }
  required init?(coder: NSCoder) { nil }
  deinit { running?.over = true }
  override var isFlipped: Bool { true }
  static let most: CGFloat = 208
  func renew() {
    guard let g = editor.engine else { return }; running?.over = true; let t = Turn(), n = node, s = spec, k = density; running = t
    DispatchQueue.global(qos: .utility).async { [weak self] in
      let im = g.shared { pause in Painter(g.scene, g.archive).preview(n, s, in: CGSize(width: Self.most * k, height: Self.most * k)) { _ = pause(); return !t.over } }
      DispatchQueue.main.async { guard let self, !t.over else { return }; self.picture = im; self.tall.constant = im.map { max(($0.height > 0 ? CGFloat($0.height) / k : 0).rounded(), 24) } ?? 24; self.needsDisplay = true } } }
  override func draw(_ r: NSRect) {
    let p = NSBezierPath(roundedRect: bounds, xRadius: UI.radius, yRadius: UI.radius); guard let im = picture, let c = NSGraphicsContext.current?.cgContext else { UI.field.setFill(); p.fill(); return }
    if spec.format == .jpg { NSColor.white.setFill(); p.fill() } else { Checker.draw(under: .clear, p, bounds) }
    let m = CGFloat(im.width) / max(CGFloat(im.height), 1), w = min(bounds.width, bounds.height * m), q = NSRect(x: ((bounds.width - w) / 2).rounded(), y: ((bounds.height - w / m) / 2).rounded(), width: w, height: w / m)
    c.saveGState(); p.addClip(); c.translateBy(x: 0, y: q.minY + q.maxY); c.scaleBy(x: 1, y: -1); c.interpolationQuality = .high; c.draw(im, in: q); c.restoreGState(); UI.line.setStroke(); NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: UI.radius, yRadius: UI.radius).stroke() }
}

extension NSMenu {
  /// The same commands for Tern's own menu, so there is one list of them.
  func entries() -> [MenuEntry] {
    items.map { i in
      if i.isSeparatorItem { return .separator }
      let f = i.keyEquivalentModifierMask, named = ["\u{8}": "⌫", "\u{7f}": "⌫"], k = i.keyEquivalent.isEmpty ? "" : (f.contains(.control) ? "⌃" : "") + (f.contains(.option) ? "⌥" : "") + (f.contains(.shift) ? "⇧" : "") + (f.contains(.command) ? "⌘" : "") + (named[i.keyEquivalent] ?? i.keyEquivalent.uppercased())
      if let s = i.submenu, s.items.isEmpty, let d = s.delegate { var e = MenuEntry(i.title, enabled: i.isEnabled); e.more = [MenuEntry("", enabled: false)]; e.later = { d.menuNeedsUpdate?(s); return s.entries() }; return e }
      if let s = i.submenu { var e = MenuEntry(i.title, enabled: i.isEnabled); e.more = s.entries(); return e }
      // The layers under the pointer are listed with the sign the layer list has for them.
      let n = i.representedObject as? Node
      var m = MenuEntry(i.title, icon: n.map(Editor.icon), shortcut: MenuBar.keys[i.title] ?? k, checked: i.state == .on, enabled: i.isEnabled, destructive: i.title == "Delete") { if let a = i.action { NSApp.sendAction(a, to: i.target, from: i) } }; if n?.p.pinned == true { m.mark = "lock" }; return m }
  }
}
