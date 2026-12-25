import Foundation
import CryptoKit

extension Scene {
  /// Test support only: a paint as files with a moving picture are believed to have it, with the bytes of the GIF in `animatedImage` and a still in `image`. The app never writes this, because no file made elsewhere has been seen with one yet.
  public func checkGif(_ n: Node, _ list: PaintList, _ i: Int, _ gif: Data, frame: Int = 0, still: Bool = true, _ a: Archive) throws -> Step {
    try recorded(a) {
      let p = try Photo(gif, name: "Moving"), bytes = Array(Insecure.SHA1.hash(data: gif)), h = bytes.map { String(format: "%02x", $0) }.joined()
      addImage("images/" + h, gif, recorder!, a); addImage("images/" + p.hash, p.data, recorder!, a); var raw = try rawPaints(n, list); guard raw.indices.contains(i) else { throw Refusal(message: "No paint there") }
      var ch = try record(p).filter { (try? fieldID("Paint", $0.key)) != nil }; ch["animatedImage"] = try rewrite("Image", Data([0]), ["hash": encoded(bytes.count) + Data(bytes)]); ch["animationFrame"] = encoded(frame); ch["imageScaleMode"] = encoded(2); if !still { ch["image"] = .some(nil) }
      raw[i] = try rewrite("Paint", raw[i], ch); try put(n, [list.rawValue: encoded(list: raw)]); if list == .fills { n.p.fills = shownPaints(n, .fills) ?? [] } else { n.p.strokes = shownPaints(n, .strokes) ?? [] }; n.dirty() } }
}
