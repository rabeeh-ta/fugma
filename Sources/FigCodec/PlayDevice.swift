import CoreGraphics
import Foundation

/// The device a page shows its prototypes in, by the name the file has for it.
/// https://help.figma.com/hc/en-us/articles/21158597546391
public struct PlayDevice: Equatable {
  /// Such as "APPLE_IPHONE_16_WHITE": the maker, the device and the model.
  public let id: String, size: CGSize
  public init(_ i: String, _ s: CGSize) { id = i; size = s }
  /// Those whose names were seen in files from Figma. Others are shown as well, but can't be chosen: nobody here knows how Figma writes them.
  public static let known = [PlayDevice("APPLE_IPHONE_16_WHITE", CGSize(width: 393, height: 852)), PlayDevice("APPLE_IPHONE_16_PLUS_ULTRAMARINE", CGSize(width: 430, height: 932)), PlayDevice("APPLE_IPHONE_15_PRO_NATURALTITANIUM", CGSize(width: 393, height: 852))]
  private static let words = ["IPHONE": "iPhone", "IPAD": "iPad", "MACBOOK": "MacBook", "IMAC": "iMac", "SE": "SE", "TV": "TV", "XL": "XL", "NATURALTITANIUM": "Natural Titanium"], sizes: Set = ["PLUS", "PRO", "MAX", "MINI", "AIR", "ULTRA", "SE", "XL"]
  private static func say(_ l: ArraySlice<Substring>) -> String { l.map { words[String($0)] ?? ($0.first?.isNumber == true ? String($0) : $0.capitalized) }.joined(separator: " ") }
  /// Where the name of the device ends: after its last number, or the word for its size.
  private var parts: (name: ArraySlice<Substring>, model: ArraySlice<Substring>) {
    var l = id.split(separator: "_")[...]; if l.first == "APPLE" { l = l.dropFirst() }; let end = l.lastIndex { $0.contains(where: \.isNumber) || Self.sizes.contains(String($0)) } ?? l.startIndex; return l.isEmpty ? (l, l) : (l[...end], l[(end + 1)...]) }
  /// "iPhone 16 Plus"
  public var name: String { let n = Self.say(parts.name); return n.isEmpty ? "Device" : n }
  /// "Ultramarine"
  public var model: String { Self.say(parts.model) }
}
extension PlaySetting {
  /// The device, lying on its side when the page says so. nil without one, and for Custom size and Presentation, which have no frame.
  public var shown: PlayDevice? { guard device == .preset, let z = size, z.width > 20, z.height > 20 else { return nil }; return PlayDevice(identifier, turned && z.height > z.width ? CGSize(width: z.height, height: z.width) : z) }
}
extension Scene {
  /// Chooses the device for the prototypes of a page, in the form files from Figma have. nil: none.
  public func changePlay(page: Int, device d: PlayDevice?) throws -> Step { try write(device: d.map { ("PRESET", $0.size, $0.id) }, page) }
  /// The one that fills the window, for slides.
  public func changePlayPresentation(page: Int) throws -> Step { try write(device: ("PRESENTATION", .zero, ""), page) }
  private func write(device d: (type: String, size: CGSize, id: String)?, _ page: Int) throws -> Step {
    guard pages.indices.contains(page) else { throw Refusal(message: "That isn't a page") }; guard (try? fieldID("NodeChange", "prototypeDevice")) != nil else { throw Refusal(message: "This file is too old for that") }
    let i = pages[page], v: Data? = try d.map { try rewrite("PrototypeDevice", Data([0]), ["type": enumeration("PrototypeDeviceType", $0.type), "size": encoded($0.size.width, $0.size.height), "presetIdentifier": encoded(text: $0.id), "rotation": enumeration("DeviceRotation", "NONE")]) }
    return try recorded { if let r = recorder { note(i, r) }; try patch(i, ["prototypeDevice": v]) } }
}
