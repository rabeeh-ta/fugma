import AppKit
import FigCodec

/// Making sections, by drawing one or around what is selected.
extension Editor {
  @objc func wrapInSection() { if multi.stops() { return }; act { g in guard !picked.isEmpty else { throw Refusal("Select the frames to put in a section") }; let r = try g.scene.wrapInSection(picked); return (r.0, [r.1]) } }
  func drawSection(_ f: CGRect, _ parent: Node) {
    act { g in let p = g.scene.ground(parent), r = try g.scene.createSection(in: p, frame: f.applying(p.toPage.inverted())); return (r.0, [r.1]) }; tool() }
}
