import Foundation
import CoreGraphics

extension SavedWork {
  /// What a design looks like with the work that waits for it, drawn from the files alone. Nothing is locked or written, so whoever opens the design finds the work as it was.
  /// Nil when nothing waits, the work is for another version, or every page is empty. Takes a thread with a large stack.
  public static func picture(of u: URL, _ size: CGSize, limit: Int = 150 << 20) -> CGImage? {
    let fm = FileManager.default, keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
    let l = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)) ?? []).filter { $0.pathExtension == "work" && (try? read($0, infoOnly: true))?.0.path == u.path }
      .map { f in (f, try? f.resourceValues(forKeys: Set(keys))) }.sorted { ($0.1?.contentModificationDate ?? .distantPast) > ($1.1?.contentModificationDate ?? .distantPast) }
    guard let (f, v) = l.first, (v?.fileSize ?? 0) < limit, let a = try? Archive(u), let (i, s, _) = try? read(f), i.version == a.version, !s.edits.isEmpty, let c = try? a.view("canvas.fig"), let doc = try? FigDocument(canvas: c), let scene = try? Scene(doc) else { return nil }
    guard (try? scene.restore(Found(file: f, info: i, date: s.date, layers: s.edits.count, fits: true, kept: s.kept, follows: false), a)) != nil else { return nil }; let painter = Painter(scene, a)
    for k in scene.pages.indices { if let p = try? scene.page(k), let im = painter.view(p, size) { return im } }; return nil }
}
extension Painter {
  /// All of a page in the middle of a picture of this size, with a little room around it. Nil when the page is empty. Small things are not blown up beyond `most`.
  func view(_ page: Node, _ size: CGSize, most: CGFloat = 1, pause: (() -> Bool)? = nil) -> CGImage? {
    let b = Self.bounds(page); guard !b.isNull, b.width > 0 || b.height > 0 else { return nil }; let k = min(most, size.width * 0.92 / max(b.width, 1), size.height * 0.92 / max(b.height, 1))
    return render(page, CGRect(x: b.midX - size.width / k / 2, y: b.midY - size.height / k / 2, width: size.width / k, height: size.height / k), scale: k, pause: pause) }
}
