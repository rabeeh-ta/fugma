import CoreGraphics
import Foundation

/// What a page says about how its prototypes are played.
public struct PlaySetting { public enum Device: Int { case none, preset, custom, presentation }
  public var device = Device.none, size: CGSize?
  /// Every frame has the shape of a slide, 16 to 9.
  public var wide = false }

extension Scene {
  /// https://help.figma.com/hc/en-us/articles/360040318013
  public func playSetting(_ page: Int) -> PlaySetting {
    var s = PlaySetting(); let i = pages[page]; if let d = try? own(i)["prototypeDevice"], let f = try? fields("PrototypeDevice", d) {
      s.device = f["type"].flatMap { d in try? read(d) { try $0.varuint() } }.flatMap(PlaySetting.Device.init) ?? .none; s.size = f["size"].flatMap { d in try? read(d) { try $0.point() } }.map { CGSize(width: $0.x, height: $0.y) } }
    let l = screens(i).compactMap { try? load($0).size }; s.wide = !l.isEmpty && l.allSatisfy { $0.height > 0 && abs($0.width / $0.height - 16 / 9) < 0.01 }; return s }
}
