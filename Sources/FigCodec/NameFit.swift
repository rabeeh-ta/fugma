import CoreGraphics

/// Long names of variables and styles, such as "Colours/Grey/2", made to fit a narrow place.
public enum NameFit {
  /// The last part alone says little, so the group right before it stays with it as long as there is any room: "…/Grey/2", "Grey/2", "Gr…/2" and only then "2".
  public static func short(_ s: String, _ room: CGFloat, _ width: (String) -> CGFloat) -> String {
    if width(s) <= room { return s }; let l = s.split(separator: "/").map { $0.drop { $0 == " " }.reversed().drop { $0 == " " }.reversed() }.map { String($0) }.filter { !$0.isEmpty }; guard l.count > 1 else { return s }
    for k in 1..<max(l.count - 1, 1) where k < l.count - 1 { let t = "…/" + l[k...].joined(separator: "/"); if width(t) <= room { return t } }
    let up = l[l.count - 2], end = l[l.count - 1]; if width(up + "/" + end) <= room { return up + "/" + end }
    var n = up.count - 1; while n >= 2 { var a = String(up.prefix(n)); while a.last == " " { a.removeLast() }; let t = a + "…/" + end; if width(t) <= room { return t }; n -= 1 }
    return end }
}
