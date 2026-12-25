import AppKit
import FigCodec

/// The color around the screens of a page while its prototypes play. It stands in the Prototype tab when nothing is selected.
/// https://help.figma.com/hc/en-us/articles/21158597546391
final class PlayGroundRow {
  private unowned let editor: Editor
  /// One field for as long as the window is there, so a picker that is open stays with it.
  let field = ColorField()
  init(_ e: Editor) {
    editor = e; field.hasAlpha = false; field.hex.toolTip = "Background color of the prototype"; field.hex.setAccessibilityLabel("Background color of the prototype")
    field.pick = { [weak self] c in self?.save(c) } }
  func group(_ g: Engine) -> Group {
    let c = g.sync { g.scene.playSetting(editor.pageIndex).ground }; field.set(c.map { NSColor(srgbRed: $0[0], green: $0[1], blue: $0[2], alpha: 1) } ?? Player.dark, enabled: true); return Group("Background", [field]) }
  private func save(_ c: NSColor) {
    let v = Array(c.parts.prefix(3)), i = editor.pageIndex; editor.act { g in (try g.scene.changePlay(page: i, ground: v), nil) }; editor.fill(editor.canvas.selected) }
}
/// Where the screens lie while a prototype plays. It draws nothing, so its color shows wherever a screen is partly clear.
final class PlayArea: NSView { override var isFlipped: Bool { true } }
