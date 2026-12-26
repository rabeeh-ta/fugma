import Foundation

/// The order of a menu, by the words of its items. An empty word is a line between groups.
public indirect enum MenuSlot: ExpressibleByStringLiteral, Sendable {
  case item(String), more(String, [MenuSlot])
  public init(stringLiteral s: String) { self = .item(s) }
}

public indirect enum MenuRow<T> { case item(T), line, more(String, [MenuRow<T>]) }

public enum MenuPlan {
  /// Puts what there is in the order of `plan`. What the plan doesn't name comes back beside it, so nothing gets lost unseen.
  public static func arrange<T>(_ l: [(title: String, item: T)], _ plan: [MenuSlot]) -> (rows: [MenuRow<T>], rest: [(title: String, item: T)]) {
    var left = l.map(Optional.some)
    func go(_ p: [MenuSlot]) -> [MenuRow<T>] {
      var out: [MenuRow<T>] = [], cut = false
      func put(_ r: MenuRow<T>) { if cut, !out.isEmpty { out.append(.line) }; cut = false; out.append(r) }
      for s in p {
        switch s {
        case .item(""): cut = true
        case .item(let t): for i in left.indices { if let x = left[i], x.title == t { put(.item(x.item)); left[i] = nil } }
        case .more(let t, let q): let r = go(q); if !r.isEmpty { put(.more(t, r)) } } }
      return out }
    let r = go(plan); return (r, left.compactMap { $0 }) }

  /// Words with "/" between them, for tests.
  public static func words(_ l: [MenuRow<String>]) -> [String] {
    l.flatMap { r -> [String] in switch r { case .item(let s): [s]; case .line: ["|"]; case .more(let t, let q): [t + ">"] + words(q) + ["<"] } } }

  /// A right click on a layer.
  public static let layer: [MenuSlot] = [
    "Copy", "Paste here", "Paste to replace", .more("Copy/Paste as", [.more("Copy as code", ["CSS", "iOS", "Android"]), "Copy as SVG", "Copy as PNG", "Copy link to selection", "", "Copy properties", "Paste properties"]), "",
    "Select layer", "Move to page", "", "Bring to front", "Send to back", "",
    "Group selection", "Frame selection", "Wrap in new section", "Ungroup", "Rename", "Rename layers", "Flatten", "Outline stroke", "Split vector", .more("Create brush", ["Stretch brush", "Scatter brush"]), "Use as mask", "Remove mask", "",
    "Add auto layout", "Remove auto layout", .more("More layout options", ["Suggest auto layout", "Remove all auto layout"]), "Create component", "Combine as variants", "Add starting point", "Wrap in new slot", "Convert to slot", "Delete contents", "Reset slot", "Detach instance", "Reset all changes", "Swap instance", .more("Main component", ["Go to main component", "Restore main component", "Push changes to main component", "Add variant"]), "Return to instance", "Check designs", "",
    "Show/Hide", "Lock/Unlock", "", "Flip horizontal", "Flip vertical"]

  /// The menus of the app. What only this app has comes last in the menu it fits.
  public static let bar: [(title: String, slots: [MenuSlot])] = [
    ("File", ["New design file", "New from Sketch file…", "Open…", "", "Place image…", "", "Save", "Export selected…", "Export…", "Export .fig…", "", "Close Tab", "Reopen Closed Tab", "", "Compare with…",
      .more("Page", ["Add new page", "Add page divider", "", "Rename page", "Duplicate page", "Delete page"])]),
    ("Edit", ["Undo", "Redo", "", "Cut", "Copy", "Paste", .more("Copy as", ["Copy text", .more("Copy as code", ["CSS", "iOS", "Android"]), "Copy as SVG", "Copy as PNG", "Copy link to selection"]), "Paste here", "Paste over selection", "Paste to replace", "Duplicate", "Delete", "",
      "Find…", "Find and Replace…", "Replace Colors and Fonts…", "", "Copy properties", "Paste properties", "", "Pick color", "", "Select all", "Select none", "Select inverse", "Select all with", "Select matching layers", "Select layer…", "",
      "Variables…", "Change variable mode"]),
    ("View", ["Pixel grid", .more("Pixel preview", ["Show pixel preview", "Pixel preview at 1x", "Pixel preview at 2x"]), "Snap to pixel grid", "Layout guides", "Rulers", .more("Outlines", ["Show outlines", "Include hidden layers", "Include object bounds"]), "Annotations", "Additional labels", "Memory usage", "", .more("Interface Scale", ["Reset to Default", "Make Larger", "Make Smaller"]), "Show/Hide UI", "Minimize UI", "", "Zoom in", "Zoom out", "Zoom to 100%", "Zoom to fit", "Zoom to selection", "",
      "Previous page", "Next page", "Previous frame", "Next frame", "", "Inspect", "Preview", "Present", "Show Full Screen", "Always Show Tabs When Presenting", "",
      .more("Theme", ["Light", "Dark", "System theme"]), "", "Go to Page or Screen…", "Back to the Last View", "Forward Again", "All annotations"]),
    ("Object", ["Group selection", "Frame selection", "Ungroup", "Wrap in new section", "Use as mask", "", "Add auto layout", "Suggest auto layout", "Remove auto layout", "Remove all auto layout", "Update layout version for selection", "Update layout version for page", "Resize to fit", "", "Create component", "Create multiple components", "Reset all changes", "Detach instance",
      .more("Main component", ["Go to main component", "Restore main component", "Push changes to main component", "Return to instance"]), "Wrap in new slot", "Convert to slot", "Combine as variants", "Add variant", "", "Bring to front", "Bring forward", "Send backward", "Send to back", "",
      "Flip horizontal", "Flip vertical", "", "Rotate 180°", "Rotate 90° left", "Rotate 90° right", "", "Flatten", "Outline stroke", .more("Boolean groups", ["Union", "Subtract", "Intersect", "Exclude"]), "",
      "Show/Hide selection", "Lock/Unlock selection", "Unlock all objects", "", "Collapse layers", "Rename…", "Remove fill", "Remove stroke", "Swap fill and stroke", "",
      "Mark as ready for dev", "Replace every use…", "Delete contents", "Reset slot", .more("Repeat", ["Radial repeat", "Linear repeat, horizontal", "Linear repeat, vertical"])]),
    ("Text", ["Bold", "Italic", "Underline", "Strikethrough", "Create link", "", "Bulleted list", "Numbered list", "", .more("Alignment", ["Text align left", "Text align center", "Text align right", "Text align justified", "", "Text align top", "Text align middle", "Text align bottom"]),
      .more("Text direction", ["Left to right", "Right to left"]), .more("Case", ["Original case", "Uppercase", "Lowercase", "Title case", "Small caps"]), "", "Spell check"]),
    ("Arrange", ["Align left", "Align horizontal centers", "Align right", "Align top", "Align vertical centers", "Align bottom", "", "Tidy up", "", "Distribute horizontal spacing", "Distribute vertical spacing"]),
    ("Vector", ["Edit object", "", "Simplify vector", "Offset vector", "Split vector", "", .more("Create brush", ["Stretch brush", "Scatter brush"])]),
    ("Window", ["Minimize", "Zoom", "", "New Window", "Move Tab to New Window", "", "Next Tab", "Previous Tab", "Go to Tab"]),
    ("Help", ["Find an Action…", "Keyboard shortcuts"])]
}
