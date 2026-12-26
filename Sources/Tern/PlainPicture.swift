import AppKit
import FigCodec

/// What an image fill shows before a file is chosen: "A visual placeholder of gray and white checkers is applied to the layer's fill until you choose a file", https://help.figma.com/hc/en-us/articles/360040028034.
/// It is a picture like any other, 512 by 512, so every app shows the same.
enum PlainPicture {
  static let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAgAAAAIAAQMAAADOtka5AAAAAXNSR0IArs4c6QAAAAZQTFRF////5eXlCYLQawAAAKFJREFUeNrt2KERAAAIAzH2XxqqsTguGFxE5VflOnf5AAAAAAAAfgEGBAAAAAAAsAE7AAAAAAAA0A8AAAAAAADoBwAAAAAAAPQDAAAAAAAA+gEAAAAAAAD9AAAAAAAAgH4AAAAAAABAPwAAAAAAAKAfAAAAAAAA0A8AAAAAAADoBwAAAAAAAPQDAAAAAAAA+gEAAAAAAAD9wIAAAAAAADwHBlx9w7J6Yw99AAAAAElFTkSuQmCC")!
  static let photo = try? Photo(png, name: "Image")
  static func isPlain(_ p: Paint) -> Bool { p.type == 5 && p.still != nil && p.still == photo?.hash }
}
extension Editor {
  /// Turns a paint of what is selected into a picture that is still to be chosen.
  func plainPicture(_ n: Node, _ list: PaintList, _ i: Int) { guard let p = PlainPicture.photo else { return }; let l = picked.contains { $0 === n } ? picked : [n]; work.open = (list, i); act { g in (try g.scene.fill(l, with: p, list, at: i, g.archive), l) } }
}
