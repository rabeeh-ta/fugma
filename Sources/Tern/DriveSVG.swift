import AppKit
import FigCodec

/// Files held over the canvas, as the system tells it about them.
private final class HeldFiles: NSObject, NSDraggingInfo {
  let board: NSPasteboard, spot: NSPoint; weak var window: NSWindow?
  init(_ l: [URL], _ p: NSPoint, _ w: NSWindow?) { board = NSPasteboard(name: .init("test-held-files")); board.clearContents(); board.writeObjects(l as [NSURL]); spot = p; window = w }
  var draggingDestinationWindow: NSWindow? { window }; var draggingSourceOperationMask: NSDragOperation { .copy }; var draggingLocation: NSPoint { spot }; var draggedImageLocation: NSPoint { spot }; var draggedImage: NSImage? { nil }
  var draggingPasteboard: NSPasteboard { board }; var draggingSource: Any? { nil }; var draggingSequenceNumber: Int { 1 }; func slideDraggedImage(to p: NSPoint) {}
  var draggingFormation: NSDraggingFormation = .none, animatesToDestination = false, numberOfValidItemsForDrop = 1; var springLoadingHighlight: NSSpringLoadingHighlight { .none }; func resetSpringLoading() {}
  func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions = [], for v: NSView?, classes: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:], using f: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
}
/// Test commands for drawings from outside.
extension Driver {
  func drawings(_ w: [String], _ line: String) -> Bool {
    let c = editor.canvas; func files() -> [URL] { line.firstIndex(of: "/").map { String(line[$0...]).components(separatedBy: "|").map { URL(fileURLWithPath: $0) } } ?? [] }
    switch w[0] {
    case "holdfiles":     // holdfiles x y /file|/file : files held over the canvas, not let go
      let d = HeldFiles(files(), at(w[1], w[2]), c.window); _ = c.draggingEntered(d); let o = c.draggingUpdated(d); log += "held: \(o.isEmpty ? "not taken" : "taken") over \(c.hovered?.p.name ?? "nothing")\n"
    case "letgo" where w.count > 3:         // letgo x y /file|/file : and let go. Alone it ends a drag, see DriveArrange
      let d = HeldFiles(files(), at(w[1], w[2]), c.window); log += "let go: \(c.draggingUpdated(d).isEmpty ? false : c.performDragOperation(d))\n"; c.hover(nil)
    case "copyfiles": Share.board.clearContents(); Share.board.writeObjects(files() as [NSURL]); Share.board.setString(files().map(\.lastPathComponent).joined(separator: "\n"), forType: .string); log += "copied: \(Outside.layers(on: Share.board).count) for the canvas, \(Outside.on(Share.board).count) for a fill\n"       // as the Finder does
    case "copytext": if let u = files().first, let s = try? String(contentsOf: u, encoding: .utf8) { Share.board.clearContents(); Share.board.setString(s, forType: .string) }       // copytext /file : what is in it, as an editor copies it
    case "placefiles": editor.placeInView(files().map { .file($0) })       // as chosen in Place image
    case "pressright":    // pressright x y : where the menu opens, for Paste here
      if let e = NSEvent.mouseEvent(with: .rightMouseDown, location: at(w[1], w[2]), modifierFlags: [], timestamp: 0, windowNumber: c.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { _ = c.menu(for: e) }
    case "pasteherenow":  // the app asks where the real pointer is, which a script can't move: the point it took is written down to compare with
      if let q = editor.hands.pressed { log += String(format: "pointer at %.1f,%.1f on the page\n", c.origin.x + q.x / c.zoom, c.origin.y + q.y / c.zoom) }; editor.pasteHere()
    case "tree":          // tree : the chosen layers with everything in them
      func go(_ n: Node, _ d: Int) { let f = n.pageFrame; guard d < 12 else { return }
        log += String(repeating: "  ", count: d) + "\(n.p.name ?? "") \(n.isGroup ? "GROUP" : n.p.type ?? "")\(n.p.mask == true ? " mask \(n.p.maskType ?? 9)" : "")\((n.p.opacity ?? 1) < 1 ? " \(Field.text(Double((n.p.opacity ?? 1) * 100)))%" : "")\((n.p.effects ?? []).isEmpty ? "" : " effects \(n.p.effects!.map(\.type))") [\([f.minX, f.minY, f.width, f.height].map { Field.text(Double($0)) }.joined(separator: ","))]\n"; for k in n.children.prefix(30) { go(k, d + 1) } }
      editor.engine?.sync { for n in c.selection { go(n, 0) } }
    case "undoname": log += "undo: \(editor.undo.canUndo ? editor.undo.undoActionName : "nothing")\n"
    default: return false }
    return true }
}
