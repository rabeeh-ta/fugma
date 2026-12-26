import AppKit
import FigCodec

/// How well typed letters fit a name. Higher is better, nil when they don't.
struct Fuzzy {
  private let text: [UInt8], starts: [Int]
  /// Letters without their accents, in lower case; everything else counts as a gap between words.
  private static func plain(_ s: String) -> [UInt8] {
    // Most names are plain letters, which need no help from the system.
    if s.utf8.allSatisfy({ $0 < 128 }) { return s.utf8.map { $0 > 64 && $0 < 91 ? $0 + 32 : ($0 > 47 && $0 < 58) || ($0 > 96 && $0 < 123) ? $0 : 32 } }
    return s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased().utf8.map { $0 > 127 || ($0 > 47 && $0 < 58) || ($0 > 96 && $0 < 123) ? $0 : 32 } }
  init(_ s: String) { let t = Self.plain(s); text = t; starts = t.indices.filter { t[$0] != 32 && ($0 == 0 || t[$0 - 1] == 32) } }
  struct Query { let words: [[UInt8]], all: [UInt8]; var isEmpty: Bool { all.isEmpty }
    init(_ s: String) { words = Fuzzy.plain(s).split(separator: 32).map(Array.init); all = words.reduce([]) { $0 + $1 } } }
  private func has(_ w: [UInt8], at i: Int) -> Bool { i + w.count <= text.count && zip(w, text[i...]).allSatisfy(==) }
  func score(_ q: Query) -> Int? {
    guard !q.isEmpty else { return 0 }; let short = min(text.count, 60) / 3
    // Each word starts a word of the name. In the same order is better, from the front best.
    var at = -1, inOrder = true, whole = 0, first = Int.max, ok = true, used = Set<Int>()
    for w in q.words { let l = starts.indices.filter { !used.contains($0) && has(w, at: starts[$0]) }; guard let k = l.first(where: { $0 > at }) ?? l.first else { ok = false; break }
      if k < at { inOrder = false }; at = k; used.insert(k); first = min(first, k); let e = starts[k] + w.count; if e == text.count || text[e] == 32 { whole += 1 } }
    if ok { return 900 + (inOrder ? 40 : 0) + (first == 0 ? 50 : 0) + whole * 20 / q.words.count + (whole == q.words.count && q.words.count == starts.count ? 60 : 0) - short }
    // First letters: "btf" for Bring to Front.
    if q.all.count > 1, starts.count >= q.all.count, zip(q.all, starts).allSatisfy({ $0 == text[$1] }) { return 800 - short }
    // Somewhere inside a word.
    if q.all.count > 2, q.words.allSatisfy({ w in text.indices.contains { has(w, at: $0) } }) { return 600 - short }
    // The letters in order, starting at a word, with few gaps.
    guard q.all.count > 2 else { return nil }; var best: Int?
    for s in starts where text[s] == q.all[0] {
      var i = s, gaps = 0, k = 0
      while i < text.count, k < q.all.count { if text[i] == q.all[k] { k += 1 } else if k > 0, i + 1 < text.count, text[i] != 32, !(text[i + 1] == q.all[k] && text[i] == 32) { gaps += 1 }; i += 1 }
      if k == q.all.count, gaps <= q.all.count { best = max(best ?? 0, 400 - gaps * 12 - short) } }
    return best
  }
}

/// Everything that can be done, read from the menus each time so that nothing is forgotten.
struct Command {
  enum Kind { case menu(NSMenuItem, AnyObject), page(Int), run(() -> Void) }
  let kind: Kind, title: String, place: String, keys: String, on: Bool, checked: Bool, id: String?; private let names: Names
  /// Made at the first letter, not when the panel opens.
  private final class Names { let l: [String]; init(_ l: [String]) { self.l = l }; lazy var all = l.map(Fuzzy.init) }
  init(_ k: Kind, _ t: String, place: String, keys: String = "", on: Bool = true, checked: Bool = false, id: String? = nil, also: String = "") {
    kind = k; title = t; self.place = place; self.keys = keys; self.on = on; self.checked = checked; self.id = id; names = Names([t, place + " " + t] + (also.isEmpty ? [] : [also])) }
  func score(_ q: Fuzzy.Query) -> Int? {
    let n = names.all, a = n[0].score(q), b = n[1].score(q).map { $0 - 150 }, c = n.count > 2 ? n[2].score(q).map { $0 - 120 } : nil
    guard let best = [a, b, c].compactMap({ $0 }).max() else { return nil }; if case .page = kind { return best - 25 }; return best }

  /// Other words people use for the same thing.
  private static let also = ["save": "save local copy", "placeImages": "place image/video photo picture", "renamePicked": "rename selection layers", "flipRulers": "show or hide rulers", "flipGrids": "show or hide layout guides grid", "combineUnion": "union selection boolean", "combineSubtract": "subtract selection boolean", "combineIntersect": "intersect selection boolean", "combineExclude": "exclude selection boolean", "flattenShapes": "flatten selection", "outlineBorders": "outline stroke selection", "flipLabels": "property labels show hide", "flipNotes": "show or hide annotations", "flipPixels": "show or hide pixel grid", "reads": "use text direction rtl ltr", "newDesign": "create file", "newFromSketch": "import open", "browse": "import", "export": "save as download fig", "exportLayers": "download png svg pdf image", "undoEdit": "back", "duplicateLayer": "duplicate selection in place clone copy", "copyPicture": "image screenshot", "groupLayers": "combine", "frameLayers": "wrap", "autoLayout": "stack flex arrange",
    "toFront": "top order", "toBack": "bottom order", "alignMiddleAcross": "center horizontal", "alignMiddleDown": "center vertical", "spaceAcross": "distribute horizontal", "spaceDown": "distribute vertical", "toggleShown": "visible hidden eye", "goToMain": "master source", "resetCopies": "revert overrides", "detachCopies": "unlink instance",
    "hotspotHints": "clickable areas links outlines prototype", "actual": "100% zoom", "fitPage": "show whole page", "zoomToSelection": "show selected layer fit", "across": "flip across mirror", "down": "flip down mirror", "remove": "delete layer erase", "pickColour": "eyedropper", "toggleSlim": "smaller panels", "light": "use light mode theme appearance", "dark": "use dark mode theme night appearance", "system": "theme auto appearance", "searchFile": "find layers text", "shortcuts": "keyboard keys help", "present": "slideshow presentation", "play": "preview run", "togglePanels": "show or hide ui sidebar interface", "toggle": "dev mode use dev mode developer", "goTo": "jump navigate", "replaceAll": "change substitute swap color font text"]
  /// The keys the way menus write them.
  static func keys(_ i: NSMenuItem) -> String {
    let (k, f) = KeyMap.usual(i); guard !k.isEmpty else { return MenuBar.keys[i.title] ?? "" }
    let named = ["\t": "⇥", "\r": "↩", "=": "+", "-": "−", "\u{F702}": "←", "\u{F703}": "→"]; return (f.contains(.control) ? "⌃" : "") + (f.contains(.option) ? "⌥" : "") + (f.contains(.shift) ? "⇧" : "") + (f.contains(.command) ? "⌘" : "") + (named[k] ?? k.uppercased()) }
  /// Items macOS adds by itself, which need the menu bar or a text field.
  private static let foreign: Set<String> = ["startDictation:", "orderFrontCharacterPalette:"]

  /// The menus, checked the way the menu bar checks them. `focus` is what has the keyboard now, for Cut, Copy and Paste.
  static func menus(_ bar: NSMenu, focus: NSResponder?, bars: (NSMenuItem) -> Bool = { _ in false }) -> [Command] {
    var out: [Command] = []
    func target(_ i: NSMenuItem, _ a: Selector) -> AnyObject? {
      if let t = i.target { return t }; var r = focus; while let k = r { if k.responds(to: a) { return k }; r = k.nextResponder }
      // As in the menu bar, the window's delegate comes after the views: that is where Copy and Select All are for layers.
      if let d = (focus as? NSView)?.window?.delegate, d.responds(to: a) { return d }; return nil }
    func go(_ m: NSMenu, _ place: String) {
      if let d = m.delegate, d.responds(to: #selector(NSMenuDelegate.menuNeedsUpdate(_:))) { d.menuNeedsUpdate?(m) }
      for i in m.items where !i.isSeparatorItem && !i.isHidden {
        if let s = i.submenu { if s.title == "AutoFill" { continue }; go(s, s.title); continue }     // macOS adds that one, for text fields
        guard let a = i.action, !foreign.contains(NSStringFromSelector(a)), a != #selector(Editor.commandPanel) else { continue }
        let t = target(i, a); var on = t != nil
        if m.autoenablesItems { if let v = t as? NSMenuItemValidation { on = v.validateMenuItem(i) } else if let v = t as? NSUserInterfaceValidations { on = v.validateUserInterfaceItem(i) } } else { on = i.isEnabled }
        let n = NSStringFromSelector(a), key = n + (i.tag == 0 ? "" : "#\(i.tag)") + ((i.representedObject as? String).map { "@" + $0 } ?? "")
        out.append(Command(.menu(i, t ?? NSNull()), i.title.replacingOccurrences(of: "…", with: ""), place: place, keys: keys(i), on: on && !bars(i), checked: i.state == .on, id: key, also: also[n.replacingOccurrences(of: ":", with: "")] ?? "")) } }
    for i in bar.items { if let m = i.submenu { go(m, m.title) } }
    return out
  }
}

/// Type what you want to do.
final class CommandPanel: NSView, NSTextFieldDelegate {
  static let wide: CGFloat = 520
  let input = NSTextField(), box = QuickScroll(); private let all: [Command], recent: [String]; private(set) var shown: [Command?] = []; private var heads: [Int: String] = [:]
  var run: (Command) -> Void = { _ in }
  /// Beside the actions, the components of the file. `tabs` switches between the two.
  let tabs = Segmented([.init("All", help: "All actions"), .init("Assets", help: "Assets (⇧I)")], help: "What to look through"); private(set) var assets: AssetPicks?
  override var isFlipped: Bool { true }
  init(_ l: [Command], recent: [String], height: CGFloat) {
    all = l; self.recent = recent; super.init(frame: NSRect(x: 0, y: 0, width: Self.wide, height: height))
    input.isBordered = false; input.drawsBackground = false; input.focusRingType = .none; input.font = UI.font(13); input.textColor = UI.ink; input.delegate = self; input.cell?.isScrollable = true; input.cell?.wraps = false
    ask(Self.words)
    input.frame = NSRect(x: 42, y: 13, width: Self.wide - 56, height: 22); addSubview(input); box.frame = NSRect(x: 1, y: 85, width: Self.wide - 2, height: height - 87); addSubview(box)
    tabs.tabs = true; tabs.frame = NSRect(x: 12, y: 57, width: tabs.intrinsicContentSize.width, height: UI.height); tabs.pick = { [weak self] in self?.turn($0) }; addSubview(tabs)
    let b = box.list; b.sticky = true; b.rowHeight = 30; b.name = "Actions"; b.make = { [weak self] in self?.row($0) ?? QuickRow() }; b.act = { [weak self] in self?.act($0) }
    filter() }
  required init?(coder: NSCoder) { nil }
  override func draw(_ r: NSRect) { UI.symbol("command", 14, UI.dim)?.paint(in: NSRect(x: 12, y: 12, width: 24, height: 24)); UI.line.setFill(); NSRect(x: 1, y: 48, width: bounds.width - 2, height: 1).fill() }
  private func row(_ i: Int) -> QuickRow {
    guard shown.indices.contains(i) else { return QuickRow() }; guard let c = shown[i] else { return QuickRow(title: heads[i] ?? "") }
    // Under its own heading a row needs no menu name.
    let place = heads.isEmpty || heads.filter { $0.key < i }.max { $0.key < $1.key }?.value == "Recent" ? c.place : ""
    return QuickRow(title: c.title, detail: [place, KeyMap.label(c.keys)].filter { !$0.isEmpty }.joined(separator: "   "), icon: c.checked ? "checkmark" : { if case .page = c.kind { return "doc" }; return "" }(), dim: !c.on, words: FileSearch.split(input.stringValue)) }
  /// Goes to one of the two parts. What was typed stays.
  func turn(_ i: Int) {
    guard let e = editor else { return }; tabs.index = i; if i == 1, assets == nil { let v = AssetPicks(e, box.frame); assets = v; addSubview(v); v.look.frame = NSRect(x: Self.wide - 12 - UI.height, y: 57, width: UI.height, height: UI.height); addSubview(v.look)
      v.choose = { [weak self, weak e] c, instead in guard self != nil else { return }; Popup.current?.close(); Later.run("command") { e?.chosen(c, instead: instead) } } }
    box.isHidden = i == 1; assets?.isHidden = i != 1; assets?.look.isHidden = i != 1; ask(i == 1 ? "Search components" : Self.words); filter(); window?.makeFirstResponder(input); input.currentEditor()?.selectedRange = NSRange(location: (input.stringValue as NSString).length, length: 0) }
  /// The window these belong to. Only needed for the components.
  weak var editor: Editor?
  static let words = "Type what you want to do, or a page"
  private func ask(_ t: String) { input.placeholderAttributedString = NSAttributedString(string: t, attributes: [.font: UI.font(13), .foregroundColor: UI.dim]); input.setAccessibilityLabel(t); input.cell?.setAccessibilityLabel(t) }
  private func act(_ i: Int) { guard shown.indices.contains(i), let c = shown[i] else { return }; if c.on { run(c) } else { NSSound.beep() } }
  func filter() {
    if tabs.index == 1, let assets { assets.search(input.stringValue); return }
    // Words that say nothing about which command is meant never empty the list.
    var q = Fuzzy.Query(input.stringValue); if !q.isEmpty, !all.contains(where: { $0.score(q) != nil }) { let w = input.stringValue.lowercased().split(separator: " ").filter { !["use", "show", "hide", "or", "and", "the", "a", "of", "in", "on", "to", "my", "all", "selection", "selected", "mode", "tool", "turn", "enable", "layer", "layers"].contains($0) }; if !w.isEmpty { q = Fuzzy.Query(w.joined(separator: " ")) } }
    shown = []; heads = [:]; var kinds: [QuickRow.Kind] = []
    func head(_ t: String) { heads[shown.count] = t; shown.append(nil); kinds.append(.header) }
    func add(_ l: [Command]) { shown += l.map { $0 }; kinds += l.map { _ in .item } }
    if q.isEmpty {
      let last = recent.compactMap { r in all.first { $0.id == r && $0.on } }.prefix(6); if !last.isEmpty { head("Recent"); add(Array(last)) }
      var order: [String] = [], by: [String: [Command]] = [:]; for c in all where c.on { if by[c.place] == nil { order.append(c.place) }; by[c.place, default: []].append(c) }
      for p in order { head(p); add(by[p]!) }
    } else {
      let l = all.enumerated().compactMap { i, c in c.score(q).map { s in (c, s + (c.on ? 0 : -2000) + (c.id.flatMap(recent.firstIndex).map { max(12 - $0, 2) } ?? 0), i) } }
      add(l.sorted { ($0.1, $1.2) > ($1.1, $0.2) }.prefix(200).map(\.0)) }
    box.list.empty = "Nothing matches “\(input.stringValue)”."; box.list.set(kinds); box.top(); if !kinds.isEmpty { box.list.step(1); box.top() }
  }
  func controlTextDidChange(_ n: Notification) { filter() }
  func control(_ c: NSControl, textView t: NSTextView, doCommandBy s: Selector) -> Bool {
    // Control and Tab go to the other part, as between tabs elsewhere.
    if s == #selector(NSWindow.selectNextKeyView(_:)) || s == #selector(NSWindow.selectPreviousKeyView(_:)) { turn(tabs.index == 1 ? 0 : 1); return true }
    if tabs.index == 1, assets?.press(s) == true { return true }
    switch s {
    case #selector(moveUp(_:)), #selector(insertBacktab(_:)): box.list.step(-1)
    case #selector(moveDown(_:)), #selector(insertTab(_:)): box.list.step(1)
    case #selector(scrollPageDown(_:)), #selector(pageDown(_:)): for _ in 0..<8 { box.list.step(1) }
    case #selector(scrollPageUp(_:)), #selector(pageUp(_:)): for _ in 0..<8 { box.list.step(-1) }
    case #selector(insertNewline(_:)): box.list.choose()
    case #selector(cancelOperation(_:)): Popup.current?.close()
    default: return false }
    return true }
}

extension Editor {
  private static let kept = "recentActions"
  static var recentActions: [String] { get { Share.store.stringArray(forKey: kept) ?? [] } set { Share.store.set(Array(newValue.prefix(12)), forKey: kept) } }

  /// Adds the command panel, and finding and replacing, to the finished menus.
  func commandMenus(_ bar: NSMenu) {
    func item(_ m: NSMenu, _ t: String, _ a: Selector, _ k: String, _ f: NSEvent.ModifierFlags = .command, at: Int) -> NSMenuItem { let i = NSMenuItem(title: t, action: a, keyEquivalent: k); i.keyEquivalentModifierMask = f; i.target = self; m.insertItem(i, at: at); return i }
    if let m = bar.items.first(where: { $0.submenu?.title == "Help" })?.submenu { _ = item(m, "Find an Action…", #selector(commandPanel), "k", at: 0)
      let second = item(m, "Find an Action…", #selector(commandPanel), "/", at: 1); second.isHidden = true; second.allowsKeyEquivalentWhenHidden = true }
    if let m = bar.items.first(where: { $0.submenu?.title == "Edit" })?.submenu { let at = m.items.firstIndex { $0.action == #selector(Browser.searchFile) }.map { $0 + 1 } ?? m.items.count; _ = item(m, "Find and Replace…", #selector(findAndReplace), "f", [.command, .option], at: at); _ = item(m, "Replace Colors and Fonts…", #selector(replaceAll), "", at: at + 1) }
  }
  /// What can be done now: menus, tools and views that only have a key, and pages.
  func allCommands(focus: NSResponder?) -> [Command] {
    guard let bar = NSApp.mainMenu else { return [] }; var out = Command.menus(bar, focus: focus, bars: focusBoard.bars)
    let open = engine != nil && browser.player == nil, some = open && canvas.selected != nil
    func own(_ t: String, _ place: String, _ keys: String, _ also: String, on: Bool = true, _ f: @escaping () -> Void) { out.append(Command(.run(f), t, place: place, keys: keys, on: open && on && (focusBoard.view == nil || place == "Preferences"), id: "own " + t, also: also)) }
    // Every tool of the toolbar, under its own name.
    let more = ["FRAME": "draw screen artboard", "ROUNDED_RECTANGLE": "draw box square", "ELLIPSE": "draw circle", "LINE": "draw", "ARROW": "draw", "TEXT": "add type write", "MOVE": "select pointer", "HAND": "pan", "SCALE": "resize proportionally", "SECTION": "draw group area", "SLICE": "export region", "REGULAR_POLYGON": "draw triangle", "STAR": "draw", "PEN": "draw vector path", "PENCIL": "draw freehand", "BRUSH": "draw paint", "NOTE": "note comment developers"]
    for t in ToolDock.sets.flatMap(\.1) { if let also = more[t.id] { own(t.name + " Tool", "Tools", t.key, also + " enable") { [weak self] in self?.dock.use(t.id) } } }
    // What has no button of its own on the screen.
    own("Layers Panel", "Panels", "", "pages file left") { [weak self] in self?.browser.lookFile() }; own("Assets Panel", "Panels", "", "components library left") { [weak self] in self?.browser.lookAssets() }; own("Styles Panel", "Panels", "", "colors text effects variables library left") { [weak self] in self?.browser.lookStyles() }
    own("Quick insert", "Tools", "⇧I", "component instance asset add place swap") { [weak self] in self?.quickInsert() }
    own("Multi-edit variants", "Object", "Q", "component set variants together bulk", on: multi.isOn || multi.canStart) { [weak self] in self?.multi.toggle() }
    own("Adjust ruler guides", "View", "", "add remove place lines page keyboard", on: canvas.page != nil) { [weak self] in self?.adjustGuides() }
    own("Check designs", "Object", "", "lint hard coded values variables styles contrast consistency", on: !picked.isEmpty) { [weak self] in self?.checkDesigns() }
    own("Multi-edit text", "Text", "↩", "several texts bulk words", on: manyTexts != nil) { [weak self] in self?.editTexts() }
    own("Move to page…", "Object", "", "send layers other page", on: canSend) { [weak self] in self?.choosePage() }
    own("Crop image", "Object", "", "picture trim aspect ratio", on: canCropPicked) { [weak self] in self?.cropPicked() }
    own("Rasterize Selection", "Object", "", "image picture bitmap flatten png", on: some) { [weak self] in self?.rasterize() }
    own("Find a Layer…", "Panels", "", "search filter kind count layers") { [weak self] in self?.filterLayers() }; own("Find a Page…", "Panels", "", "search pages") { [weak self] in self?.browser.lookFile(); self?.pages.search() }
    own("Open Variables from JSON…", "Variables", "", "import design tokens collection") { [weak self] in guard let self else { return }; if modes.list == nil { modes.variables() }; modes.list?.bring(nil) }
    own("Interactions on This Screen…", "Prototype", "", "links list prototype", on: linker.on && some) { [weak self] in self?.linker.listInside() }
    own("Remove All Interactions", "Prototype", "", "links delete clear connections noodles page prototype") { [weak self] in self?.linker.removeAll() }
    for (n, z) in Self.sizes.flatMap(\.sizes) { own("Add Frame: \(n)", "Tools", "", "screen size preset \(Int(z.width)) × \(Int(z.height))") { [weak self] in self?.addScreen(n, z) } }
    own("Enhanced contrast mode", "Preferences", "", "accessibility setting " + (Enhanced.on ? "on" : "off")) { Enhanced.choose(!Enhanced.on) }
    own("Adapt content for screen readers", "Preferences", "", "accessibility setting voiceover " + (ReaderContent.on ? "on" : "off")) { ReaderContent.on.toggle() }
    if ready { own("Duplicate file", "File", "", "copy of this design") { [weak self] in self?.duplicateFile() }; own("Rename file", "File", "", "name of this design") { [weak self] in self?.fileHead.menu().first { $0.title == "Rename" }?.run() } }
    for p in profileEntries() where p.enabled && !p.checked { own(p.title, "File", "", "color profile sRGB Display P3 assign convert", p.run) }
    for p in preferences() where p.usable && p.title != "Snap to pixel grid" { own(p.title, "Preferences", p.shortcut, "setting " + (p.checked ? "on" : "off"), p.run) }
    if handover.inspecting { out = lookCommands(out) }
    // Menus stay together, whoever adds to them.
    var order: [String] = []; for c in out where !order.contains(c.place) { order.append(c.place) }; for t in ["Agent Access", appName] { if let i = order.firstIndex(of: t) { order.append(order.remove(at: i)) } };     // About and Quit are not what people come for
     let by = Dictionary(grouping: out, by: \.place); out = order.flatMap { by[$0]! }
    if open { for (i, p) in pages.items.enumerated() where !PageList.isDivider(p) { out.append(Command(.page(i), p, place: i == pageIndex ? "This page" : "Pages")) } }
    return out
  }
  @objc func commandPanel() { actions(assets: false) }
  func actions(assets: Bool) {
    if Popup.current?.stage?.subviews.first is CommandPanel { Popup.current?.close(); return }
    let root = browser.shell.content; guard browser.showing == nil, root.window != nil else { NSSound.beep(); return }
    let f = window.firstResponder, focus = (f === window || f == nil) ? canvas : f, b = root.bounds
    let v = CommandPanel(allCommands(focus: focus), recent: Self.recentActions, height: min(440, b.height - 110)); v.run = { [weak self] in self?.run($0) }; v.editor = self; if assets { v.turn(1) }
    Popup.show(v, from: NSRect(x: b.midX - CommandPanel.wide / 2, y: root.isFlipped ? 60 : b.height - 60, width: CommandPanel.wide, height: 0), in: root, focus: v.input)
  }
  func run(_ c: Command) {
    Popup.current?.close(); if let id = c.id { Self.recentActions = [id] + Self.recentActions.filter { $0 != id } }
    // After the panel is gone, so that the action finds the window as it was.
    Later.run("command") { [weak self] in switch c.kind { case .menu(let i, let t): _ = NSApp.sendAction(i.action!, to: t, from: i); case .page(let p): self?.browser.goPage(p); case .run(let f): f() } }
  }
}
