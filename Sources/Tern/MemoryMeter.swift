import AppKit
import FigCodec

/// How much memory Fugma uses, how much this Mac has, and how much the layers take.
/// https://help.figma.com/hc/en-us/articles/360040528173
enum Memory {
  static var used: Int {
    var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4)
    let r = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }; return r == KERN_SUCCESS ? Int(i.phys_footprint) : 0 }
  static let all = Int(ProcessInfo.processInfo.physicalMemory)
  /// "512 B", "12 KB", "3.4 MB", "16 GB"
  static func text(_ n: Int) -> String {
    var v = Double(n), k = 0; while v >= 999.5, k < 3 { v /= 1024; k += 1 }
    return (v < 9.95 && k > 0 ? String(format: "%.1f", v).replacingOccurrences(of: ".0", with: "") : String(Int(v.rounded()))) + [" B", " KB", " MB", " GB"][k] }
  static func share(_ used: Int) -> String { let p = Double(used) / Double(max(all, 1)) * 100; return p > 0 && p < 1 ? "<1%" : "\(Int(p.rounded()))%" }
}
extension Prefs {
  static var memory: Bool { get { Share.store.bool(forKey: "memoryMeter") } set { Share.store.set(newValue, forKey: "memoryMeter") } }
  static var layerMemory: Bool { get { Share.store.bool(forKey: "layerMemory") } set { Share.store.set(newValue, forKey: "layerMemory") } }
}

/// The bar that fills with what is used. Red when nearly nothing is left.
final class MemoryBar: NSView {
  private(set) var used = Memory.used; private var clock: Timer?; var told: ((Int) -> Void)?
  override init(frame f: NSRect) { super.init(frame: f); setAccessibilityElement(true); setAccessibilityRole(.levelIndicator); setAccessibilityLabel("Memory usage") }
  required init?(coder: NSCoder) { nil }
  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 4) }
  override func accessibilityValue() -> Any? { Memory.share(used) + ", " + Memory.text(used) + " of " + Memory.text(Memory.all) }
  static func isHigh(_ n: Int) -> Bool { Double(n) >= Double(Memory.all) * 0.9 }
  /// Only looks while it can be seen.
  override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); turn() }
  override func viewDidHide() { super.viewDidHide(); turn() }
  override func viewDidUnhide() { super.viewDidUnhide(); turn() }
  private func turn() { clock?.invalidate(); clock = nil; guard window != nil, !isHiddenOrHasHiddenAncestor else { return }; look()
    let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.look() }; t.tolerance = 0.5; RunLoop.main.add(t, forMode: .common); clock = t }
  private func look() { used = Memory.used; needsDisplay = true; told?(used) }
  override func draw(_ r: NSRect) {
    let whole = NSRect(x: 0, y: (bounds.height - 4) / 2, width: bounds.width, height: 4); UI.line.setFill(); NSBezierPath(roundedRect: whole, xRadius: 2, yRadius: 2).fill()
    var part = whole; part.size.width = max(4, whole.width * min(1, CGFloat(used) / CGFloat(max(Memory.all, 1)))); (Self.isHigh(used) ? UI.danger : UI.accent).setFill(); NSBezierPath(roundedRect: part, xRadius: 2, yRadius: 2).fill() }
  deinit { clock?.invalidate() }
}

/// The meter under the layer list.
final class MemoryMeter: NSView {
  init(manage: @escaping () -> Void) {
    super.init(frame: .zero); let bar = MemoryBar(), title = label("Memory usage", 11, UI.ink, .semibold), share = label("", 11, UI.dim), more = Button("Manage memory", .ghost, size: .compact, help: "How much memory this design takes", run: manage)
    bar.told = { [weak share] n in share?.stringValue = Memory.share(n); share?.textColor = MemoryBar.isHigh(n) ? UI.danger : UI.dim }
    for v in [title, share, bar, more] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
    NSLayoutConstraint.activate([heightAnchor.constraint(equalToConstant: 80), title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16), title.topAnchor.constraint(equalTo: topAnchor, constant: 13), share.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16), share.firstBaselineAnchor.constraint(equalTo: title.firstBaselineAnchor), title.trailingAnchor.constraint(lessThanOrEqualTo: share.leadingAnchor, constant: -8),
      bar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16), bar.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16), bar.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 7), more.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8), more.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: 7)]) }
  required init?(coder: NSCoder) { nil }
  override func draw(_ r: NSRect) { UI.line.setFill(); NSRect(x: 0, y: isFlipped ? 0 : bounds.height - 1, width: bounds.width, height: 1).fill() }
}

/// "Manage memory": what is used now, the switch for sizes in the layer list, and what helps.
final class MemorySheet: NSView {
  let sizes = Toggle("Show memory in layers panel", isOn: Prefs.layerMemory); override var isFlipped: Bool { true }
  private static let tips = ["Delete hidden layers nobody needs.", "Use component properties instead of many variants.", "Split a very large library into several files.", "Make pictures smaller that are much larger than where they are used."]
  init(changed: @escaping () -> Void) {
    super.init(frame: NSRect(x: 0, y: 0, width: 300, height: 10)); setAccessibilityRole(.group); setAccessibilityLabel("Manage memory"); var y: CGFloat = 14
    func words(_ s: String, _ c: NSColor, _ w: NSFont.Weight = .regular, x: CGFloat = 14, gap: CGFloat = 6) -> NSTextField { let l = NSTextField(wrappingLabelWithString: s); l.font = UI.font(11, w); l.textColor = c; let wide = 286 - x; l.frame = NSRect(x: x - 2, y: y, width: wide + 4, height: ceil(l.sizeThatFits(NSSize(width: wide + 4, height: 400)).height)); addSubview(l); y = l.frame.maxY + gap; return l }
    let now = words(" ", UI.ink, .semibold), bar = MemoryBar(frame: NSRect(x: 14, y: y, width: 272, height: 4)); bar.told = { [weak now] n in now?.stringValue = "\(Memory.text(n)) of \(Memory.text(Memory.all)) (\(Memory.share(n)))" }; addSubview(bar); y += 12
    _ = words("Everything Fugma has open, out of the memory of this Mac.", UI.dim, gap: 12)
    sizes.translatesAutoresizingMaskIntoConstraints = true; sizes.frame = NSRect(x: 14, y: y, width: 272, height: 24); sizes.changed = { Prefs.layerMemory = $0; changed() }; addSubview(sizes); y += 26
    _ = words("How much each layer takes with everything in it. Pictures don't count.", UI.dim, x: 38, gap: 14)
    _ = words("Memory-reduction tips", UI.ink, .semibold); for t in Self.tips { let dot = label("•", 11, UI.dim); dot.setAccessibilityElement(false); dot.translatesAutoresizingMaskIntoConstraints = true; dot.frame = NSRect(x: 14, y: y, width: 10, height: ceil(dot.intrinsicContentSize.height)); addSubview(dot); _ = words(t, UI.dim, x: 26, gap: 4) }; frame.size.height = y + 10 }
  required init?(coder: NSCoder) { nil }
}

/// Keeps the sizes shown in the layer list. They are worked out beside everything else, soon after a change.
final class Weigher {
  private unowned let editor: Editor; private struct Key: Equatable { var engine: ObjectIdentifier, page: Int, revision: Int }
  private var known: (key: Key, all: Weights)?, busy = false, soon: DispatchWorkItem?
  private(set) var took = 0.0
  init(_ e: Editor) { editor = e }
  private var now: Key? { editor.engine.map { Key(engine: ObjectIdentifier($0), page: editor.pageIndex, revision: editor.revision) } }
  /// What stands beside a layer. Layers in an instance have no record of their own.
  func text(_ n: Node) -> String { [Editor.moves(n) ? "GIF" : "", weight(n)].filter { !$0.isEmpty }.joined(separator: "  ") }
  private func weight(_ n: Node) -> String {
    guard Prefs.layerMemory, let k = now else { return "" }; if known?.key != k { changed() }
    guard !n.insideInstance, let l = known, l.key.engine == k.engine, l.key.page == k.page else { return "" }; let w = l.all[n.index]; return w > 0 ? Memory.text(w) : "" }
  /// Something changed. Waits until the changes stop for a moment.
  func changed() { if editor.engine?.scene.hasGifs == true { DispatchQueue.main.async { [weak self] in self?.show() } }; guard Prefs.layerMemory else { return }; soon?.cancel(); let w = DispatchWorkItem { [weak self] in self?.weigh() }; soon = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: w) }
  private func weigh() {
    guard Prefs.layerMemory, !busy, editor.ready, let g = editor.engine, let k = now, known?.key != k, let page = g.scene.shown?.index else { return }; busy = true
    g.aside { [weak self, weak g] in guard let g else { return }; let t = Date(), w = g.scene.weights(under: page) { f in f(); g.breathe() }, ms = Date().timeIntervalSince(t) * 1000
      DispatchQueue.main.async { guard let self else { return }; self.busy = false; self.took = ms; if self.now?.engine == k.engine, self.now?.page == k.page { self.known = (k, w); self.show() }; if self.now != k { self.changed() } } } }
  /// Writes the sizes beside the rows that are there.
  func show() { let l = editor.layers; l.enumerateAvailableRowViews { _, r in if let n = l.item(atRow: r) as? Node, let v = l.view(atColumn: 0, row: r, makeIfNecessary: false) { Self.mark(v, self.text(n)) } } }
  static let id = NSUserInterfaceItemIdentifier("memory")
  static func mark(_ v: NSView, _ s: String) { guard let t = v.subviews.first(where: { $0.identifier == id }) as? NSTextField, t.stringValue != s else { return }; t.stringValue = s; t.setAccessibilityLabel(s.isEmpty ? nil : s.hasPrefix("GIF") ? s : "Memory " + s) }
}

extension Editor {
  @objc func flipMemory() { Prefs.memory.toggle(); showMemory() }
  func showMemory() { if Prefs.memory, meter == nil { let m = MemoryMeter { [weak self] in self?.memoryWindow() }; meter = m; fileStack.addArrangedSubview(m); m.widthAnchor.constraint(equalTo: fileStack.widthAnchor).isActive = true }; meter?.isHidden = !Prefs.memory }
  func memoryWindow() {
    guard let r = window.stage else { return }; Popup.current?.close(); let s = MemorySheet { [weak self] in guard let w = self?.weigher else { return }; w.show(); w.changed() }, v = TitledPanel("Manage memory", s), h = v.frame.height, b = r.bounds, y = b.midY + h / 2
    Popup.show(v, from: NSRect(x: b.midX - v.frame.width / 2, y: r.isFlipped ? b.height - y : y, width: v.frame.width, height: 0), in: r, focus: s.sizes) }
}

extension Driver {
  /// memory meter | window | sizes : shows them; without a word says what the rows of the layer list show.
  func memoryLine(_ w: String?) {
    let e = editor; switch w {
    case "meter": e.flipMemory()
    case "window": e.memoryWindow()
    case "sizes": Prefs.layerMemory.toggle(); e.weigher.show(); e.weigher.changed()
    default: log += "memory: meter \(e.meter?.isHidden == false ? "shown" : "hidden"), rows"; for r in 0..<min(e.layers.numberOfRows, 12) { if let n = e.layers.item(atRow: r) as? Node { log += " \(n.p.name ?? "")=\(e.weigher.text(n))" } }; log += String(format: ", weighed in %.1f ms\n", e.weigher.took) } }
}
