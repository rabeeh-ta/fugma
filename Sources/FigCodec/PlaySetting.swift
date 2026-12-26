import CoreGraphics
import Foundation

/// What a page says about how its prototypes are played.
public struct PlaySetting { public enum Device: Int { case none, preset, custom, presentation }
  public var device = Device.none, size: CGSize?
  /// Figma's name for the device, and whether it lies on its side.
  public var identifier = "", turned = false
  /// Every frame has the shape of a slide, 16 to 9.
  public var wide = false
  /// The color around the screens, if the page has one of its own. Red, green, blue and how much it covers.
  /// https://help.figma.com/hc/en-us/articles/21158597546391
  public var ground: [CGFloat]? }

extension Scene {
  /// Gives the prototypes of a page a color of their own around the screens.
  public func changePlay(page: Int, ground c: [CGFloat]) throws -> Step {
    guard pages.indices.contains(page), c.count > 2, c.allSatisfy(\.isFinite) else { throw Refusal(message: "That isn't a color") }; guard (try? fieldID("NodeChange", "prototypeBackgroundColor")) != nil else { throw Refusal(message: "This file is too old for that") }
    let v = c.prefix(3).map { min(max($0, 0), 1) }, i = pages[page]; return try recorded { if let r = recorder { note(i, r) }; try patch(i, ["prototypeBackgroundColor": encoded(v[0], v[1], v[2], 1)]) } }
  /// https://help.figma.com/hc/en-us/articles/360040318013
  public func playSetting(_ page: Int) -> PlaySetting {
    var s = PlaySetting(); let i = pages[page]; if let c = (try? own(i)["prototypeBackgroundColor"]).flatMap({ d in try? read(d) { try $0.color() } }), c.count == 4 { s.ground = c }
    if let d = try? own(i)["prototypeDevice"], let f = try? fields("PrototypeDevice", d) {
      s.device = f["type"].flatMap { d in try? read(d) { try $0.varuint() } }.flatMap(PlaySetting.Device.init) ?? .none; s.size = f["size"].flatMap { d in try? read(d) { try $0.point() } }.map { CGSize(width: $0.x, height: $0.y) }
      s.identifier = f["presetIdentifier"].flatMap { d in try? read(d) { try $0.string() } } ?? ""; s.turned = f["rotation"].flatMap { d in try? read(d) { try $0.varuint() } } == 1 }
    let l = screens(i).compactMap { try? load($0).size }; s.wide = !l.isEmpty && l.allSatisfy { $0.height > 0 && abs($0.width / $0.height - 16 / 9) < 0.01 }; return s }
}
