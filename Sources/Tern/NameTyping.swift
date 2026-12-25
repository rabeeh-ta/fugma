import AppKit
import FigCodec

/// Types a new name in the place where the name of a frame, section or component stands on the canvas. Return, Tab or a click elsewhere keep it, Escape brings the old one back.
final class NameTyping {
  private unowned let editor: Editor; private var field: Field?, layer: Node?, watch: NSObjectProtocol?
  init(_ e: Editor) { editor = e }
  var isOpen: Bool { field != nil }
  func begin(_ n: Node) {
    end(); let c = editor.canvas; guard editor.canRename(n), editor.ready, let r = c.names.place(of: n) else { return }
    let f = Field(numeric: false, help: "Layer name"); f.value = n.p.name ?? ""; f.translatesAutoresizingMaskIntoConstraints = true; c.addSubview(f); field = f; layer = n; place(r)
    f.commit = { [weak self] in self?.editor.rename(n, $0) }
    guard let input = f.subviews.first(where: { ($0 as? NSTextField)?.isEditable == true }) as? NSTextField else { return }
    c.window?.makeFirstResponder(input); input.currentEditor()?.selectAll(nil)
    watch = NotificationCenter.default.addObserver(forName: NSControl.textDidEndEditingNotification, object: input, queue: nil) { [weak self, weak f] _ in DispatchQueue.main.async { if let self, self.field === f { self.end() } } } }
  private func place(_ r: CGRect) { field?.frame = CGRect(x: (r.minX - 6).rounded(), y: (r.midY - 12).rounded(), width: min(max(r.width + 28, 120), 320), height: 24) }
  /// Stays with its frame while the canvas moves, and goes once the name is out of view.
  func follow() { guard field != nil, let n = layer else { return }; if let r = editor.canvas.names.place(of: n) { place(r) } else { end() } }
  func end() {
    guard let f = field else { return }; field = nil; layer = nil; if let w = watch { NotificationCenter.default.removeObserver(w) }; watch = nil
    let c = editor.canvas; if let w = c.window, let t = w.firstResponder as? NSView, t.isDescendant(of: f) { w.makeFirstResponder(c) }; f.removeFromSuperview() }
}

extension Editor {
  private static var typing: UInt8 = 0
  var nameTyping: NameTyping { if let t = objc_getAssociatedObject(self, &Self.typing) as? NameTyping { return t }; let t = NameTyping(self); objc_setAssociatedObject(self, &Self.typing, t, .OBJC_ASSOCIATION_RETAIN); return t }
}
