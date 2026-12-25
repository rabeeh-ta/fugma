import AppKit
import FigCodec

/// The kinds of styles in the order the panel lists them, and what they are called.
extension StyleKind {
  static let all: [StyleKind] = [.text, .fill, .effect, .grid]
  /// In "Edit … style" and "Create new … style".
  var word: String { switch self { case .text: return "text"; case .fill: return "color"; case .effect: return "effect"; case .grid: return "layout guide" } }
  /// Over its part of the list, and in the menu that makes one.
  var title: String { word.prefix(1).uppercased() + word.dropFirst() }
  var icon: String { switch self { case .text: return "textformat"; case .fill: return "circle.lefthalf.filled"; case .effect: return "square.on.square"; case .grid: return "grid" } }
  /// Where a style of this kind goes when nothing says more.
  var slot: StyleSlot { switch self { case .text: return .text; case .fill: return .fill; case .effect: return .effect; case .grid: return .grid } }
}
