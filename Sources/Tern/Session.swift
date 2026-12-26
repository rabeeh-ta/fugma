import AppKit
import FigCodec

/// One open file. `Editor` always works on the active one: its own properties (engine, undo, canvas.page, selection...) are
/// the live copy, and `stash` / `resume` in Browser move them in and out. A session that is not active holds no tiles.
/// With no engine it is asleep: only its place in the file is kept, and it is read again when it is shown.
final class Session {
  private static var made = 0
  /// Stays the same while the tab is open, asleep or not. Agents use it to say which file they mean.
  let id: Int
  /// The file itself, which another tab can show too.
  let file: OpenFile
  var url: URL { get { file.url } set { file.url = newValue } }; var title: String { url.deletingPathExtension().lastPathComponent }
  var engine: Engine? { get { file.engine } set { file.engine = newValue } }; var undo: FileUndo { get { file.undo } set { file.undo = newValue } }
  var unsaved: Bool { get { file.unsaved } set { file.unsaved = newValue } }; var exported: Bool { get { file.exported } set { file.exported = newValue } }; var exporting: Int { get { file.exporting } set { file.exporting = newValue } }
  var stamp: Date? { get { file.stamp } set { file.stamp = newValue } }; var own: Bool { get { file.own } set { file.own = newValue } }; var savedAs: String? { get { file.savedAs } set { file.savedAs = newValue } }
  /// The record of the page it shows, how far the file had been changed when the tab was last in front, and what waits for its page.
  var pageMark: Int?, turn = 0, then: (() -> Void)?
  var page: Node?, pageIndex = 0, pages: [String] = [], complete = false, reading = false, seen = false
  var origin = CGPoint.zero, zoom: CGFloat = 1, frameSize: CGSize?
  /// Design, Dev Mode or Prototype, as when the tab was last in front, see Handover.
  var mode: Int?
  /// The picture this design was opened with, until it is placed.
  var arriving: URL?
  var selected: [Node] = [], revision = 0
  var colours: [NSColor] = [], coloursOf: Node?
  /// Paths of layer indices, which survive a sleep: the selected layer and the open rows of the list.
  var chosen: [Int] = [], open: [[Int]] = [], listTop: CGFloat = 0
  /// What the canvas showed, for an instant return. Tiles are handed over first and turned into one picture in the background.
  var tiles: Canvas.Kept?, picture: Any?      // a surface, or an image where that failed
  /// Stands at the left of the strip as an icon.
  var pinned = false, group: String?
  /// Where to go once the page is there.
  var linked: GUID?, goal: [Int]?, goalFits = true, whole: CGRect?
  let places = Places()
  /// The design that was alone in the focus view when another tab came to the front.
  var focus: FocusBoard.Stay?
  /// Whether the file asks for fonts that aren't here, the state of the file and the number of its records when that was looked up.
  var lacks = false, fontsAt = -1, fontsOf = 0
  var search: FileSearch?, searchAt = -1, library: LibraryData?, problem: Problem?, lastSeen = Date()
  /// The search in the panel at the left, once it was opened here.
  var finding: Finding?
  /// Layers copied from this file can still be pasted once it is closed or asleep.
  func packClip() { if let c = Clip.ready, c.engine === engine { c.pack() } }
  let queue = DispatchQueue(label: "tern.search", qos: .userInitiated)
  init(_ u: URL) { file = OpenFile(u); Self.made += 1; id = Self.made }
  /// Another tab of a file that is open.
  init(beside s: Session) { file = s.file; file.twinned = true; Self.made += 1; id = Self.made }
  static func stamp(_ u: URL) -> Date? { (try? FileManager.default.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date }
  /// Layer indices from the page down to a layer.
  static func path(_ n: Node) -> [Int] { var o: [Int] = [], k: Node? = n; while let q = k, q.p.type != "CANVAS" { o.append(q.index); k = q.parent }; return o.reversed() }
  /// The layer at a path, or the deepest one on the way. Call with the document to yourself.
  static func find(_ path: [Int], in page: Node, _ kids: (Node) -> [Node] = { $0.children }) -> Node? { var n: Node?; for i in path { guard let k = kids(n ?? page).first(where: { $0.index == i }) else { break }; n = k }; return n }
  /// Can be read from disk again without losing anything.
  var canSleep: Bool { engine != nil && !isShared && !unsaved && !undo.canUndo && !undo.canRedo && !reading && exporting == 0 && engine?.scene.doc.hasChanges != true }
  func sleep() { if let n = selected.last { chosen = Self.path(n) }; packClip(); engine?.stop(); engine = nil; page = nil; selected = []; search = nil; searchAt = -1; library = nil; coloursOf = nil; undo.removeAllActions(); complete = false; pageMark = nil }
  /// The file was changed in another tab. The page is read again, at the same place and with the same layer selected.
  func reread() { if let n = selected.last { chosen = Self.path(n) }; page = nil; selected = []; tiles = nil; complete = false; search = nil; searchAt = -1; turn = file.turn }
}

/// Why a file cannot be shown, in words, and what can be done about it.
struct Problem {
  let icon: String, title: String, detail: String, again: Bool
  static func about(_ u: URL, _ e: Error) -> Problem {
    let name = "“\(u.lastPathComponent)”"
    if !FileManager.default.fileExists(atPath: u.path) { return Problem(icon: "questionmark.folder", title: "This file isn’t there any more", detail: "\(name) was moved, renamed or deleted. If it is on an external disk, connect it and try again.", again: true) }
    if !FileManager.default.isReadableFile(atPath: u.path) { return Problem(icon: "lock", title: "\(appName) can’t read this file", detail: "Your Mac account doesn’t have permission to open \(name). Change it in Finder with Get Info, then try again.", again: true) }
    let head = (try? FileHandle(forReadingFrom: u)).flatMap { h -> Data? in defer { try? h.close() }; return try? h.read(upToCount: 8) } ?? Data()
    if head.isEmpty { return Problem(icon: "doc", title: "This file is empty", detail: "\(name) has nothing in it. The download may not have finished. Get a new copy and open that.", again: true) }
    if !head.starts(with: Data("PK".utf8)) && !head.starts(with: Data("fig-".utf8)) { return Problem(icon: "doc.questionmark", title: "This isn’t a design file", detail: "\(name) ends in .fig, but there is something else inside. Ask for the file to be exported again.", again: false) }
    let broken = Problem(icon: "exclamationmark.triangle", title: "This file is damaged", detail: "Part of \(name) is missing or unreadable. The download may have been cut short. Get a new copy and open that.", again: true)
    let other = Problem(icon: "doc.questionmark", title: "This kind of file isn’t supported", detail: "\(name) was saved in a format \(appName) doesn’t know. \(appName) opens design files; boards and slides may not work.", again: false)
    switch e as? FigError {
    case .badSchema?, .unknownField?: return other
    case .badHeader?: // A sound archive without a design in it is another kind of file; an archive that does not end properly was cut short.
      return (try? Archive(u)) != nil ? other : broken
    case .decompress(let s)? where s.contains("memory"): return Problem(icon: "memorychip", title: "Not enough memory for this file", detail: "Close other tabs or apps, then try again.", again: true)
    case .truncated?, .decompress?: return broken
    case nil: return Problem(icon: "exclamationmark.triangle", title: "This file couldn’t be opened", detail: (e as NSError).localizedDescription, again: true) }
  }
}
final class ProblemView: NSView {
  init(_ p: Problem, again: @escaping () -> Void, other: @escaping () -> Void, close: @escaping () -> Void) {
    super.init(frame: .zero); fill(UI.ground)
    let e = EmptyState(icon: p.icon, p.title, p.detail)
    let row = NSStackView(views: (p.again ? [Button("Try Again", .primary, help: "Read the file again", run: again)] : []) + [Button("Open Another File…", p.again ? .secondary : .primary, help: "Open a design (⌘O)", run: other), Button("Close Tab", .secondary, help: "Close (⌘W)", run: close)]); row.spacing = 8
    let s = NSStackView(views: [e, row]); s.orientation = .vertical; s.spacing = 20; s.translatesAutoresizingMaskIntoConstraints = false; addSubview(s)
    NSLayoutConstraint.activate([s.centerXAnchor.constraint(equalTo: centerXAnchor), s.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -20), e.widthAnchor.constraint(equalToConstant: 340)])
  }
  required init?(coder: NSCoder) { nil }
}
