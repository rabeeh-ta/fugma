import AppKit

/// Questions, messages and file choosers belong to the main window and move with it, instead of being windows of their own.
/// The call returns once there is an answer, like `runModal`.
enum Sheet {
  /// For hidden tests: what was asked last, and answers to give, each the title of a button.
  static var asked = "", answers: [String] = []
  /// The window it can belong to. None while that is away or already has a sheet: then it is shown by itself, as before.
  private static var host: NSWindow? {
    guard let w = NSApp.windows.first(where: { $0 is MainWindow }), w.isVisible, w.attachedSheet == nil, NSApp.modalWindow == nil else { return nil }
    Popup.current?.close(); Tooltip.hide(); return w }
  /// The waiting loop only looks up at an event, and a file chooser answers without one.
  private static func end(_ r: NSApplication.ModalResponse) {
    NSApp.stopModal(withCode: r)
    if let e = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) { NSApp.postEvent(e, atStart: false) } }
  fileprivate static func run(_ a: NSAlert) -> NSApplication.ModalResponse {
    if Driver.hidden { Driver.asked += 1; asked = a.messageText + " | " + a.informativeText + " | " + a.buttons.map { "[\($0.title)]" }.joined(separator: " ")
      guard let t = answers.first, let i = a.buttons.firstIndex(where: { $0.title == t }) else { return .cancel }; answers.removeFirst(); return .init(rawValue: 1000 + i) }
    let w = host, d = a.dialog { i in end(i.map { .init(rawValue: NSApplication.ModalResponse.alertFirstButtonReturn.rawValue + $0) } ?? .cancel) }
    d.stand(over: w); return NSApp.runModal(for: d) }
  fileprivate static func run(_ p: NSSavePanel) -> NSApplication.ModalResponse {
    guard !Driver.hidden, let w = host else { return p.runModal() }     // in hidden runs that is cancelled unseen
    p.beginSheetModal(for: w, completionHandler: end); return NSApp.runModal(for: p) }
}
extension NSAlert {
  @discardableResult func ask() -> NSApplication.ModalResponse { Sheet.run(self) }
}
extension NSSavePanel {
  /// Also for choosing files to open: that panel is a kind of this one.
  func ask() -> NSApplication.ModalResponse { Sheet.run(self) }
}
