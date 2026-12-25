import AppKit
import FigCodec

/// Layers on the clipboard that were copied in Figma. They are read once, when they are first pasted.
enum FigmaBoard {
  private static var seen = -1, there = false, read: Result<Clip, Error>?
  private static func look() {
    let b = Share.board; guard b.changeCount != seen else { return }; seen = b.changeCount; read = nil
    // Layers copied here have a ticket. Asking for their other form would have it made for nothing.
    if let t = Clip.current?.ticket, b.string(forType: Clip.kind) == t { there = false; return }
    there = b.availableType(from: [.html]) != nil && b.data(forType: .html).map(FigmaClip.isOne) == true }
  /// Whether there are any, without reading them.
  static var has: Bool { look(); return there }
  static var clip: Clip? {
    guard has else { return nil }
    if read == nil { read = Result { guard let d = Share.board.data(forType: .html) else { throw Refusal("What was copied in Figma can’t be read") }; return Clip(try FigmaClip(d)) } }
    return try? read?.get() }
  /// Why they can't be pasted.
  static var trouble: Refusal? { guard has, case .failure(let e) = read else { return nil }; return e as? Refusal ?? Refusal("What was copied in Figma can’t be read") }
}

/// Copied layers for other apps, the way Figma puts them on the clipboard: pasted in Figma they are layers there, pasted among words they are their words.
/// They are written when somebody asks, so copying takes no longer. Pictures don't come along, as from Figma itself.
final class FigmaOffer: NSObject, NSPasteboardItemDataProvider {
  private let clip: Clip, words: String?
  /// The board doesn't keep it alive itself.
  private static var current: FigmaOffer?
  private init(_ c: Clip, _ w: String?) { clip = c; words = w }
  static func item(_ c: Clip, _ words: String?) -> NSPasteboardItem {
    let i = NSPasteboardItem(), o = FigmaOffer(c, words); current = o
    i.setString(c.ticket, forType: Clip.kind); if let words { i.setString(words, forType: .string) }; i.setDataProvider(o, forTypes: [.html]); return i }
  func pasteboard(_ b: NSPasteboard?, item: NSPasteboardItem, provideDataForType t: NSPasteboard.PasteboardType) {
    guard t == .html, let d = try? FigmaClip.html(clip.contents(), bare: true, words: words) else { return }; item.setData(d, forType: .html) }
  func pasteboardFinishedWithDataProvider(_ b: NSPasteboard) { if Self.current === self { Self.current = nil } }
}
