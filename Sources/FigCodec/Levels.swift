import CoreGraphics

/// The zoom levels squares are drawn at.
public enum CanvasLevel {
  /// Squares are this many pixels wide.
  public static let tile: CGFloat = 512
  /// Levels for each doubling of the zoom. With one, up to four times as many pixels were drawn as the screen shows; with two, up to twice as many.
  public static let steps: CGFloat = 2
  /// How many levels lower the rough picture is.
  public static let rough = Int(2 * steps), wide = Int(4 * steps)
  /// The lowest level with at least one drawn pixel for each pixel of the screen. `density` is screen pixels for each unit of the page.
  public static func level(_ density: CGFloat) -> Int { Int((log2(density) * steps - 0.01).rounded(.up)) }
  /// How much of the page one square covers.
  public static func size(_ level: Int) -> CGFloat { tile / pow(2, CGFloat(level) / steps) }
}
