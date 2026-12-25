import AppKit
import FigCodec

/// "Adapt content for screen readers": the layers in view can be read out and chosen by VoiceOver and other helpers of the system. Off until somebody switches it on, as it makes a large page long to go through.
final class ReaderContent {
  static var on: Bool { get { Share.store.bool(forKey: "readerContent") } set { guard newValue != on else { return }; Share.store.set(newValue, forKey: "readerContent"); for w in NSApp.windows { if let e = w.delegate as? Editor { e.canvas.readable.changed() } } } }
  /// One layer. What lies in it is asked for only when somebody goes in.
  fileprivate final class Part: NSAccessibilityElement {
    unowned let home: ReaderContent; weak var node: Node?
    init(_ h: ReaderContent, _ n: Node) { home = h; node = n; super.init() }
    private var opens: Bool { node.map { $0.hasChildren && $0.p.type != "BOOLEAN_OPERATION" } ?? false }
    override func accessibilityRole() -> NSAccessibility.Role? { opens ? .group : node?.p.type == "TEXT" ? .staticText : .image }
    override func accessibilityRoleDescription() -> String? { node.flatMap { home.editor?.kindName($0) } }
    override func accessibilityLabel() -> String? { node?.p.name }
    override func accessibilityValue() -> Any? { node?.p.type == "TEXT" ? node?.p.text : nil }
    override func accessibilityParent() -> Any? { guard let n = node?.parent, n !== home.canvas.page else { return home.canvas }; return home.part(n) }
    override func accessibilityChildren() -> [Any]? { guard opens, let n = node else { return [] }; return home.parts(in: n) }
    override func accessibilityFrame() -> NSRect { guard let n = node, let w = home.canvas.window else { return .zero }; return w.convertToScreen(home.canvas.convert(home.canvas.screen(n.pageFrame), to: nil)) }
    override func isAccessibilitySelected() -> Bool { node.map { n in home.canvas.selection.contains { $0 === n } } ?? false }
    override func accessibilityPerformPress() -> Bool { guard let n = node, let e = home.editor else { return false }; e.pick([n]); return true }
    override func isAccessibilityEnabled() -> Bool { true }
  }
  fileprivate unowned let canvas: Canvas; private var known: [ObjectIdentifier: Part] = [:]
  init(_ c: Canvas) { canvas = c }
  fileprivate var editor: Editor? { canvas.window?.delegate as? Editor }
  fileprivate func part(_ n: Node) -> Part { let k = ObjectIdentifier(n); if let p = known[k], p.node === n { return p }; let p = Part(self, n); known[k] = p; return p }
  /// From the top down, as in the list of layers. What is hidden is left out, and at the top what is out of view.
  fileprivate func parts(in n: Node) -> [Part] {
    let top = n === canvas.page, v = canvas.visiblePage; let l = canvas.engine?.peek { $0(n) } ?? []
    return l.reversed().lazy.filter { $0.p.visible != false && $0.p.size != nil && (!top || $0.pageFrame.intersects(v)) }.prefix(300).map(part) }
  var children: [Any]? { guard Self.on, let p = canvas.page else { return nil }; if known.count > 5000 { known = known.filter { $0.value.node != nil } }; return parts(in: p) }
  var focused: Any? { Self.on ? canvas.selected.map(part) : nil }
  /// Another selection: a reader follows it.
  func chosen() { guard Self.on, let n = canvas.selected else { return }; NSAccessibility.post(element: part(n), notification: .focusedUIElementChanged) }
  func changed() { known = [:]; NSAccessibility.post(element: canvas, notification: .layoutChanged) }
}
