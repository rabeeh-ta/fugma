import AppKit
import FigCodec
import UniformTypeIdentifiers

/// One mode of a collection from a file and to a file, all of them as one zip, and token files dropped on the window.
extension VariableList {
  private func told(_ s: String) { if let v = board.editor.root { Toast.show(s, .info, in: v) } }
  private static func count(_ n: Int, _ s: String) -> String { "\(n) \(s)\(n == 1 ? "" : "s")" }
  private static func plainName(_ s: String) -> String { s.map { "/:".contains($0) ? "-" : String($0) }.joined() }

  // MARK: Out
  func exportMenu(_ g: Modes.Group, _ k: Int) -> MenuEntry { MenuEntry("Export mode", icon: "square.and.arrow.up", enabled: !g.items.isEmpty) { [weak self] in
    guard let self, g.modes.indices.contains(k) else { return }; let m = g.modes[k], p = NSSavePanel(); p.allowedContentTypes = [.json]; p.nameFieldStringValue = Self.plainName(m.name) + ".tokens.json"; guard p.ask() == .OK, let u = p.url else { return }; export(g.id, mode: m.id, to: u) } }
  func exportAllMenu(_ g: Modes.Group) -> MenuEntry { MenuEntry("Export modes", icon: "square.and.arrow.up", enabled: !g.items.isEmpty) { [weak self] in
    let p = NSSavePanel(); p.allowedContentTypes = [.zip]; p.nameFieldStringValue = Self.plainName(g.name) + ".zip"; guard p.ask() == .OK, let u = p.url else { return }; self?.export(g.id, mode: nil, to: u) } }
  /// Variables of a collection that files of design tokens can't have yet.
  func motions(_ set: GUID) -> Int { groups.first { $0.id == set }?.items.filter(\.kind.isMotion).count ?? 0 }
  /// Without a mode, all of them in one zip.
  func export(_ set: GUID, mode: GUID?, to u: URL) {
    guard let e = engine else { return }
    DispatchQueue.global(qos: .userInitiated).async { let r = Result { let d = try e.shared { pause in mode == nil ? try e.scene.modes.bundle(of: set) { _ = pause() } : try e.scene.modes.files(of: set, only: mode) { _ = pause() }.first?.data }
        guard let d else { throw Refusal("There are no variables to export") }; try d.write(to: u, options: .atomic) }
      DispatchQueue.main.async { [weak self] in switch r { case .success: let left = self?.motions(set) ?? 0; self?.told("Exported “\(u.lastPathComponent)”" + (left > 0 ? " without \(Self.count(left, "timing or easing variable"))" : "")); case .failure(let x as Refusal): self?.board.editor.say(x); case .failure(let x): NSAlert(error: x).ask() } } } }

  // MARK: In
  func importMenu(_ g: Modes.Group, _ k: Int) -> MenuEntry { MenuEntry("Import mode", icon: "square.and.arrow.down", enabled: !g.items.isEmpty) { [weak self] in
    guard let self, g.modes.indices.contains(k) else { return }; let p = NSOpenPanel(); p.allowedContentTypes = [.json]; p.allowsMultipleSelection = false; p.prompt = "Open"; guard p.ask() == .OK, let u = p.url else { return }; importMode(u, g, k) } }
  /// Reads files aside. `then` gets them here, if the same design is still open.
  private func read<T: Sendable>(_ l: [URL], _ f: @escaping @Sendable ([(String, Data)]) throws -> T, _ then: @escaping (T) -> Void) {
    guard let e = engine else { return }; let editor = board.editor
    DispatchQueue.global(qos: .userInitiated).async { let r = Result { try f(l.map { u in guard (try u.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) < 50 << 20 else { throw Refusal("“\(u.lastPathComponent)” is too large for a file of variables") }; return (u.lastPathComponent, try Data(contentsOf: u)) }) }
      DispatchQueue.main.async { [weak self] in guard self != nil, editor.engine === e else { return }; switch r { case .success(let x): then(x); case .failure(let x as Refusal): editor.say(x); case .failure(let x): NSAlert(error: x).ask() } } } }
  /// Variables with the names and types of the tokens take their values in this mode. Nothing is added or removed.
  func importMode(_ u: URL, _ g: Modes.Group, _ k: Int) {
    let m = g.modes[k], to = (g.name, m.name)
    read([u], { try ModeFile($0[0].0, $0[0].1, for: to) }) { [weak self] f in guard let self else { return }; finish(); var told: String?
      act { m0 in let r = try m0.bring(f, to: g.id, mode: m.id); guard r.matched > 0 else { throw Refusal("No variable in “\(g.name)” has the name and type of a token in “\(f.file)”") }
        var l = [r.changed == 0 ? "“\(m.name)” has these values already" : "Updated \(Self.count(r.changed, "variable")) in “\(m.name)”"]
        if r.left > 0 { l.append("\(Self.count(r.left, "token")) matched none") }; if r.lost > 0 { l.append("\(r.lost) couldn't follow another variable and got \(r.lost == 1 ? "a plain value" : "plain values")") }; told = l.joined(separator: ", "); return r.step }
      if let told { self.told(told) } } }

  // MARK: Dropped files
  /// The collection that is open takes them while it is empty. Otherwise they become a new one, with a mode for each file.
  var taker: Modes.Group? { self.set.flatMap { !$0.library && $0.items.isEmpty ? $0 : nil } }
  static func tokenFiles(_ b: NSPasteboard) -> [URL] { ((b.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []).filter { $0.pathExtension.lowercased() == "json" } }
  func take(_ l: [URL]) {
    guard !l.isEmpty else { return }; enum Kind { case whole, modes([ModeFile]) }
    read(l, { f -> Kind in try f.contains { ModeFile.isWhole($0.1) } ? .whole : .modes(f.map { try ModeFile($0.0, $0.1) }) }) { [weak self] k in guard let self else { return }; finish()
      guard case .modes(let f) = k else { bring(l, nil); return }; let into = taker?.id; var told: String?, made: GUID?
      act { m in let n = "Collection \(self.groups.count + 1)", r = try m.make(f, name: self.groups.isEmpty ? "Variables" : n, in: into); made = r.set
        var s = ["Created \(Self.count(r.made, "variable"))" + (f.count > 1 ? " in \(f.count) modes" : "")]; if r.left > 0 { s.append("left out \(Self.count(r.left, "token"))") }; if r.lost > 0 { s.append("\(r.lost) couldn't follow another variable and got \(r.lost == 1 ? "a plain value" : "plain values")") }; told = s.joined(separator: ", "); return r.step }
      if let told { self.told(told) }; guard let made else { return }; then = { [weak self] in guard let self, let i = groups.firstIndex(where: { $0.id == made }) else { return }; open(i); if into == nil { renameSet(i) } } } }
  func aim(_ on: Bool) {
    let old = subviews.first { $0.identifier == Self.frameName }; guard on != (old != nil) else { return }; old?.removeFromSuperview()
    if on { let v = VariableDropFrame(frame: bounds); v.identifier = Self.frameName; v.autoresizingMask = [.width, .height]; addSubview(v) } }
  private static let frameName = NSUserInterfaceItemIdentifier("drop")
  override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { let on = !Self.tokenFiles(s.draggingPasteboard).isEmpty; aim(on); return on ? .copy : [] }
  override func draggingUpdated(_ s: NSDraggingInfo) -> NSDragOperation { Self.tokenFiles(s.draggingPasteboard).isEmpty ? [] : .copy }
  override func draggingExited(_ s: NSDraggingInfo?) { aim(false) }
  override func draggingEnded(_ s: NSDraggingInfo) { aim(false) }
  override func performDragOperation(_ s: NSDraggingInfo) -> Bool { aim(false); let l = Self.tokenFiles(s.draggingPasteboard); take(l); return !l.isEmpty }
}
/// Around the whole window while files are over it.
private final class VariableDropFrame: NSView {
  override func draw(_ r: NSRect) { UI.brand.setStroke(); let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: UI.big - 0.5, yRadius: UI.big - 0.5); p.lineWidth = 2; p.stroke() }
  override func hitTest(_ p: NSPoint) -> NSView? { nil }
}
