import AppKit
import FigCodec

/// Makes picture and vector files from the selected layers. Sits at the end of the right panel, when editing and when inspecting.
final class ShareOut: NSObject {
  unowned let editor: Editor
  let panel = NSStackView()
  private(set) var specs: [ExportSpec] = [ExportSpec(.png, .times(2))], stored = false, busy = false, report = ""
  private var stop = false, shown = ""
  init(_ e: Editor) { editor = e; super.init(); panel.orientation = .vertical; panel.alignment = .leading; panel.spacing = 0; panel.isHidden = true }

  /// Shows the settings of the selected layers a moment after they are selected, so selecting never waits for it.
  func fill() {
    Later.run("export") { [weak self] in self?.editor.steady("export") { guard let self else { return }
      let e = self.editor; guard e.ready, !e.handover.linking, e.points == nil, let g = e.engine, let n = e.canvas.selected else { self.panel.isHidden = true; e.asides = e.asides.filter { !$0.key.hasPrefix("export") }; if SideWindow.current?.aside.key.hasPrefix("export") == true { e.settle() }; return }
      let l = g.sync { g.scene.exports(n) }; self.stored = !l.isEmpty
      if !l.isEmpty { self.specs = l } else { self.specs = self.last }; if self.panel.isHidden || self.shown != self.state { self.show() } } }
  }
  /// What was used last, for layers without settings of their own.
  private var last: [ExportSpec] {
    get { let l = (Share.store.stringArray(forKey: "exports") ?? []).compactMap { s -> ExportSpec? in let p = s.split(separator: " ", maxSplits: 2); guard p.count > 1, let f = ExportSpec.Format(rawValue: String(p[0])), let v = Double(p[1]), v > 0 else { return nil }; return ExportSpec(f, .times(v), suffix: p.count > 2 ? String(p[2]) : "") }; return l.isEmpty ? [ExportSpec(.png, .times(2))] : l }
    set { Share.store.set(newValue.compactMap { s in if case .times(let v) = s.size { return "\(s.format.rawValue) \(v)" + (s.suffix.isEmpty ? "" : " " + s.suffix) }; return nil }, forKey: "exports") }
  }
  private static let sizes: [CGFloat] = [0.5, 0.75, 1, 1.5, 2, 3, 4]
  private func name(_ s: ExportSpec.Size) -> String { switch s { case .times(let v): return Specs.num(v) + "x"; case .width(let v): return Specs.num(v) + " wide"; case .height(let v): return Specs.num(v) + " high" } }
  private func change(_ f: (inout [ExportSpec]) -> Void) { f(&specs); if stored { write(specs) } else { last = specs; show() } }
  /// Settings that stay with the layers are part of the design: one step to undo, and other programs find them in the file.
  private func write(_ l: [ExportSpec]) { editor.act { g in (try g.scene.keep(exports: l, on: editor.picked), nil) }; fill() }
  func keep(_ on: Bool) { write(on ? specs : []) }
  func set(_ l: [ExportSpec]) { change { $0 = l } }
  /// What the controls depend on. Moving through layers with the same settings leaves them as they are.
  private var state: String { "\(specs) \(busy) \(stored) \(editor.picked.count) \(editor.canvas.selected?.p.name ?? "")" }
  private func show() {
    let at = editor.focused(in: panel); defer { editor.focus(at, in: panel) }; shown = state
    panel.arrangedSubviews.forEach { $0.removeFromSuperview() }; panel.isHidden = false
    editor.asides = editor.asides.filter { !$0.key.hasPrefix("export") }; let many = editor.picked.count
    let more = Button("", icon: "plus", .ghost, help: "Add export settings") { [weak self] in guard let self else { return }; if !stored { write(specs); return }; change { l in
      let next: CGFloat = { if case .times(let v)? = l.last?.size { return Self.sizes.first { $0 > v } ?? 1 }; return 1 }(); l.append(ExportSpec(l.last?.format ?? .png, .times(next))) } }
    // Without settings of its own a layer only has the plus. File › Export selection makes files without keeping any.
    let rows: [NSView] = !stored ? [] : specs.enumerated().map { i, s in
      let size = Dropdown(help: "Size"), kind = Dropdown(help: "File format"), away = Button("", icon: "minus", .ghost, help: "Remove") { [weak self] in self?.change { $0.remove(at: i) } }
      var all = Self.sizes.map(ExportSpec.Size.times); if !all.contains(s.size) { all.append(s.size) }
      size.items = all.map(name); size.index = all.firstIndex(of: s.size) ?? 0; size.pick = { [weak self] k in self?.change { $0[i].size = all[k] } }
      kind.items = ExportSpec.Format.allCases.map(\.rawValue); kind.index = ExportSpec.Format.allCases.firstIndex(of: s.format) ?? 0; kind.pick = { [weak self] k in self?.change { $0[i].format = ExportSpec.Format.allCases[k] } }
      let set = editor.opener("ellipsis", "Export settings", "export \(i)", "Export") { [weak self] in
        let tail = Field("", numeric: false, help: "Added to the file name"); tail.placeholder = "None"; tail.value = s.suffix; tail.commit = { t in if t != s.suffix { self?.change { if $0.indices.contains(i) { $0[i].suffix = t } } } }; return [Setting("Suffix", tail, wide: 128)] }
      for b in [set, away] { b.widthAnchor.constraint(equalToConstant: 24).isActive = true }; let two = Group.pair(size, kind); two.setContentHuggingPriority(.init(1), for: .horizontal)
      let r = NSStackView(views: [two, set, away]); r.distribution = .fill; r.spacing = 4; return r }
    let own = editor.canvas.selected?.p.name ?? "layer", go = Button(busy ? "Exporting…" : many > 1 ? "Export \(many) layers" : "Export " + (own.count > 22 ? own.prefix(21) + "…" : own), .secondary, help: "Save as files (⇧⌘E)") { [weak self] in self?.start() }; go.isEnabled = !busy
    let g = Group("Export", rows + (stored || busy ? [go] : []), accessory: more); panel.addArrangedSubview(g); g.widthAnchor.constraint(equalTo: panel.widthAnchor).isActive = true
    if SideWindow.current?.aside.key.hasPrefix("export") == true { editor.settle() }
  }

  @objc func start() { start(nil) }
  /// `l`: these layers, each with its own settings, instead of the selected ones.
  func start(_ l: [(node: Node, specs: [ExportSpec])]?) {
    guard !busy, l != nil || !editor.picked.isEmpty, editor.engine != nil else { NSSound.beep(); return }
    let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true; p.prompt = "Export Here"; p.message = "Choose a folder for the files"
    if let d = Share.store.string(forKey: "exportFolder") { p.directoryURL = URL(fileURLWithPath: d) }
    guard p.ask() == .OK, let u = p.url else { return }; Share.store.set(u.path, forKey: "exportFolder"); run(l, to: u)
  }
  /// Writes every file on another thread. Files that exist already are kept, and the new one gets a number.
  func run(_ given: [(node: Node, specs: [ExportSpec])]? = nil, to folder: URL) {
    guard !busy, let g = editor.engine, let host = editor.root else { return }
    // Layers that have settings of their own are made with those.
    let main = editor.canvas.selected, l = given ?? g.sync { editor.picked.map { n in let own = n === main ? [] : g.scene.exports(n); return (node: n, specs: own.isEmpty ? specs : own) } }; guard !l.isEmpty else { return }
    busy = true; stop = false; report = ""; if given == nil { show() }
    DispatchQueue.global(qos: .userInitiated).async { [self] in
      // Its own painter: tiles on the canvas keep being drawn meanwhile.
      let p = Painter(g.scene, g.archive); var made: [URL] = [], pictures: [String: Int] = [:], different: [String: Int] = [:], failed: [String] = [], used = Set<String>()
      for (n, all) in l { let several = Dictionary(grouping: all.map(\.format)) { $0 }.mapValues(\.count); for s in all { if stop { break }; autoreleasepool {
        let raw = g.sync { n.p.name ?? "" }
        do {
          let e = try g.shared { pause in try p.export(n, s) { _ = pause(); return !self.stop } }
          var tail = s.suffix; if tail.isEmpty, several[s.format]! > 1 { switch s.size { case .times(let v): tail = v == 1 ? "" : "@\(Specs.num(v))x"; default: tail = "@" + name(s.size).replacingOccurrences(of: " ", with: "") } }
          let base = String((raw + tail).map { "/:\\\n\r\0".contains($0) ? "-" : $0 }.prefix(120)).trimmingCharacters(in: .whitespaces); var stem = base.isEmpty || base.hasPrefix(".") ? "Layer" + base : base, i = 2; let first = stem
          func at(_ s: String, _ f: ExportSpec) -> URL { folder.appendingPathComponent(s + "." + f.format.ending) }
          while used.contains((stem + s.format.ending).lowercased()) || FileManager.default.fileExists(atPath: at(stem, s).path) { stem = first + " \(i)"; i += 1 }
          used.insert((stem + s.format.ending).lowercased()); try e.data.write(to: at(stem, s), options: .atomic); made.append(at(stem, s))
          pictures.merge(e.pictures) { $0 + $1 }; different.merge(e.different) { $0 + $1 }
        } catch { failed.append("\(raw), \(name(s.size)) \(s.format.rawValue): " + ((error as? ExportProblem)?.message ?? error.localizedDescription)) } } } }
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

extension NSMenu {
  /// The same commands for Tern's own menu, so there is one list of them.
  func entries() -> [MenuEntry] {
    items.map { i in
      if i.isSeparatorItem { return .separator }
      let f = i.keyEquivalentModifierMask, named = ["\u{8}": "⌫", "\u{7f}": "⌫"], k = i.keyEquivalent.isEmpty ? "" : (f.contains(.control) ? "⌃" : "") + (f.contains(.option) ? "⌥" : "") + (f.contains(.shift) ? "⇧" : "") + (f.contains(.command) ? "⌘" : "") + (named[i.keyEquivalent] ?? i.keyEquivalent.uppercased())
      if let s = i.submenu { var e = MenuEntry(i.title, enabled: i.isEnabled); e.more = s.entries(); return e }
      return MenuEntry(i.title, shortcut: MenuBar.keys[i.title] ?? k, checked: i.state == .on, enabled: i.isEnabled, destructive: i.title == "Delete") { if let a = i.action { NSApp.sendAction(a, to: i.target, from: i) } } }
  }
}
