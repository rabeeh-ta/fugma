import AppKit
import FigCodec

/// Typing on the canvas. Lies over the canvas while a text layer is edited and draws that layer itself, so letters appear at once.
/// The file changes once, when typing ends: one editing session is one undo step.
final class TextEditing: NSView, NSTextInputClient {
  /// What was selected when a new text was begun: it lands right above it.
  static var beneath: [Node] = []
  private struct Moment { let model: TextModel, from: Int, to: Int, mates: [Mate], reworded: Bool, arrived: [Step] }
  /// Other texts that get the same words, see `ManyTexts`, and whether anything was typed.
  var mates: [Mate]; private(set) var reworded = false
  /// What came into the file with pasted letters, such as a picture they are filled with. The change that is written in the end undoes it too.
  var arrived: [Step] = [] { didSet { for s in arrived where !brought.contains(where: { $0 === s }) { brought.append(s) } } }; private var brought: [Step] = []
  private var moment: Moment { Moment(model: model, from: from, to: to, mates: mates, reworded: reworded, arrived: arrived) }
  let editor: Editor, node: Node?, parent: Node
  private(set) var model: TextModel
  let first: TextModel; private let base: CGAffineTransform, size0: CGSize
  private var layout: TextLayout, from = 0, to = 0        // selection; `to` is where the caret is
  /// The dot of Option 8 just began a list, so a space right after it says nothing more.
  private var dot = false
  private var marked: Range<Int>?, goal: CGFloat?, past: [Moment] = [], future: [Moment] = [], lastKind = "", lastTime = Date.distantPast
  private var lit = true, blink: Timer?, over = false, before: TextModel?
  var selection: Range<Int> { min(from, to)..<max(from, to) }

  /// `first` is the text as it is in the file; `model` may already differ, for example by a font the user just chose.
  /// Where the pointer was pressed for a new text.
  private let pressed: CGPoint?
  init?(_ e: Editor, _ n: Node?, in p: Node, _ m: TextModel, first: TextModel, at base: CGAffineTransform, mates: [Mate] = []) {
    guard let l = TextLayout(m.enlarged(by: n?.grown ?? 1)) else { return nil }
    pressed = e.canvas.landed; editor = e; node = n; parent = p; model = m; self.first = first; self.base = base; self.mates = mates; size0 = n?.p.size ?? l.size; layout = l
    super.init(frame: e.canvas.bounds); autoresizingMask = [.width, .height]; wantsLayer = true
    setAccessibilityElement(true); setAccessibilityRole(.textArea); setAccessibilityLabel("Text")
  }
  required init?(coder: NSCoder) { nil }
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { !over }
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  override func hitTest(_ p: NSPoint) -> NSView? { over ? nil : super.hitTest(p) }

  func begin(at p: CGPoint?) {
    let c = editor.canvas; c.addSubview(self); c.typed = node; c.texting = true; editor.texting = self; Field.returnFocus = self; window?.makeFirstResponder(self)
    if let p { let i = layout.position(at: p.applying(place.inverted())); from = i; to = i } else { from = 0; to = model.chars.count }
    if let n = node { editor.engine?.sync { editor.engine?.painter.hiding = n }; c.invalidate(editor.area(n)) }
    window?.invalidateCursorRects(for: self); spelling = Spelling(self); awake(); tell(); Fonts.prepare(model.used)
  }
  private(set) var spelling: Spelling?
  /// Puts the right word in place of a wrong one, in its look and as an undo step of its own.
  func correct(_ r: Range<Int>, _ s: String) { put(s, in: r, ""); lastKind = "" }
  /// The panel shows how the letters look, of all texts that change along.
  private func tell() { editor.textPanel?.typing(model, selection, node, mates.map { ($0.node, $0.model) }) }
  /// Ends the session and writes the text if it changed.
  func finish() {
    guard !over else { return }; over = true; editor.untyped(); spelling?.stop(); card?.close(); marked = nil; blink?.invalidate(); inputContext?.discardMarkedText()
    let e = editor, c = e.canvas; e.lastAlignment = model.alignH; e.texting = nil; Field.returnFocus = c; if window?.firstResponder === self || !(window?.firstResponder is NSText) { window?.makeFirstResponder(c) }
    live?.stop(); e.engine?.sync { e.engine?.painter.hiding = nil }; c.texting = false; needsDisplay = true
    // Of what was pasted and undone again nothing stays in the file.
    let came = arrived; if let g = e.engine { g.sync { for s in brought.reversed() where !came.contains(where: { $0 === s }) { _ = g.scene.revert(s, g.archive) } } }
    if !mates.isEmpty { let l = results; if l.isEmpty { c.invalidate(node.map(e.area) ?? .null); e.fill(c.selected) } else { e.changeTexts(l, along: came) } }
    else if let n = node { if model.same(as: first) { c.invalidate(e.area(n)); if c.selected === n { e.fill(n) } } else { let m = model; e.changeText(n) { $0.take(came); try $0.write(n, m) } } }
    else if model.chars.contains(where: { !$0.properties.isWhitespace }) { let o = placed(CGPoint.zero); if model.base.color != first.base.color { TextPanel.inked = true }; e.addText(model, in: parent, at: o.applying(parent.p.type == "CANVAS" ? .identity : parent.toPage.inverted()), from: pressed, along: came) } else { e.fill(c.selected) }
    e.safety.changed(e); e.hands.limits.update()
    // The drawn letters stay until the canvas has caught up, so nothing flickers.
    if c.idle { removeFromSuperview() } else { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.removeFromSuperview() } }
  }
  static func settle(_ c: Canvas) { for v in c.subviews { if let t = v as? TextEditing, t.over { t.removeFromSuperview() } } }

  // MARK: Places
  private var place: CGAffineTransform { if let t = live?.place(model, layout.size) { return t }; let s = editor.engine?.scene.shift(model, from: size0, to: layout.size, in: parent) ?? .zero; return base.translatedBy(x: s.x, y: s.y) }
  /// Where new text goes, in the coordinates of its parent.
  var origin: CGPoint { placed(.zero).applying(parent.p.type == "CANVAS" ? .identity : parent.toPage.inverted()) }
  private func placed(_ p: CGPoint) -> CGPoint { p.applying(place) }
  /// Layer coordinates to this view.
  private var onView: CGAffineTransform { let c = editor.canvas; return place.concatenating(CGAffineTransform(translationX: -c.origin.x, y: -c.origin.y)).concatenating(CGAffineTransform(scaleX: c.zoom, y: c.zoom)) }
  private var box: CGRect { CGRect(origin: .zero, size: CGSize(width: max(layout.size.width, 1), height: max(layout.size.height, layout.lines.last.map { $0.top + $0.height } ?? 1))) }
  private func spot(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil).applying(onView.inverted()) }
  override func resetCursorRects() { if !over { addCursorRect(box.applying(onView).insetBy(dx: -4, dy: -4).intersection(bounds), cursor: .iBeam) } }

  // MARK: Drawing
  override func draw(_ r: NSRect) {
    guard let c = NSGraphicsContext.current?.cgContext else { return }
    let t = onView, z = sqrt(abs(t.a * t.d - t.b * t.c)); guard z > 0 else { return }
    c.saveGState(); defer { c.restoreGState() }; c.concatenate(t)
    if !over { c.setFillColor(Look.mark.withAlphaComponent(0.24).cgColor); if !selection.isEmpty { c.fill(layout.boxes(selection)) } }
    layout.draw(c, model, editor.profile)
    guard !over else { return }; if marked == nil { spelling?.draw(c, layout, z) }
    c.setStrokeColor(Look.mark.withAlphaComponent(0.7).cgColor); c.setLineWidth(1 / z); c.stroke(box)
    if let m = marked { c.setFillColor(Look.mark.cgColor); for b in layout.boxes(m) { c.fill(CGRect(x: b.minX, y: b.maxY - 1 / z, width: b.width, height: 1 / z)) } }
    if selection.isEmpty, lit { let k = layout.caret(to); c.setFillColor(Look.mark.cgColor); c.fill(CGRect(x: k.minX - 0.75 / z, y: k.minY, width: 1.5 / z, height: k.height)) }
  }
  override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); needsDisplay = true }
  private func awake() {
    lit = true; needsDisplay = true; blink?.invalidate(); guard !UI.calm else { return }
    blink = Timer.scheduledTimer(withTimeInterval: 0.53, repeats: true) { [weak self] _ in guard let self else { return }; self.lit.toggle(); if self.selection.isEmpty { self.setNeedsDisplay(self.layout.caret(self.to).applying(self.onView).insetBy(dx: -4, dy: -4)) } }
  }
  private(set) var card: LinkCard?
  /// The list of emoji at the caret.
  private(set) var emoji: EmojiCard?
  private func lookForEmoji() { if emoji == nil { guard model.emojiCode(before: to) != nil else { return }; let c = EmojiCard(self); addSubview(c); emoji = c }; emoji?.look() }
  private func moved() {
    spelling?.moved(); awake(); card?.close(); emoji?.close(); window?.invalidateCursorRects(for: self); inputContext?.invalidateCharacterCoordinates(); tell(); setAccessibilityValue(model.text)
    // Keep the caret on screen.
    let c = editor.canvas, k = layout.caret(to).applying(onView).insetBy(dx: -12, dy: -12), dx = k.maxX > bounds.maxX ? k.maxX - bounds.maxX : k.minX < 0 ? k.minX : 0, dy = k.maxY > bounds.maxY ? k.maxY - bounds.maxY : k.minY < 0 ? k.minY : 0
    if dx != 0 || dy != 0 { c.origin.x += dx / c.zoom; c.origin.y += dy / c.zoom; c.refresh() }
  }

  // MARK: Changes
  /// Remembers the text before a change. Letters typed in one go are taken back together.
  private func note(_ kind: String) {
    fresh = nil
    editor.safety.typing(editor)
    let now = Date(); if kind != lastKind || kind.isEmpty || now.timeIntervalSince(lastTime) > 1.2 { past.append(moment); if past.count > 500 { past.removeFirst() } }
    lastKind = kind; lastTime = now; future = []
  }
  /// The frames around the text, which grow with it.
  private(set) lazy var live = LiveTyping(self, editor, node)
  var drawn: CGSize { layout.size }
  /// The design around the text was laid out anew, so it may stand elsewhere.
  func settled() { guard !over else { return }; if let z = node?.p.size, editor.canvas.selection.count == 1 { editor.fields["Width"]?.value = Field.text(Double(z.width)); editor.fields["Height"]?.value = Field.text(Double(z.height)) }; needsDisplay = true; window?.invalidateCursorRects(for: self); inputContext?.invalidateCharacterCoordinates() }
  private func arrange() { if let l = TextLayout(model.enlarged(by: node?.grown ?? 1)) { layout = l; live?.follow(l.size, from: size0) }; if !over { editor.typed(model.text, node, was: first.text, in: parent) }; if model.used != ready { ready = model.used; Fonts.prepare(ready) } }
  private var ready: [TextStyle] = []
  private func put(_ s: String, in r: Range<Int>, _ kind: String) {
    note(kind); let id = model.ids.isEmpty ? 0 : !r.isEmpty ? model.ids[r.lowerBound] : model.ids[max(0, r.lowerBound - 1)], n = model.chars.count
    model.replace(r, with: s, style: id); reworded = true; arrange(); let end = r.upperBound + model.chars.count - n; from = end; to = end; goal = nil; moved()
  }
  private func go(_ m: Moment) { fresh = nil; model = m.model; mates = m.mates; reworded = m.reworded; arrived = m.arrived; from = m.from; to = m.to; marked = nil; lastKind = ""; arrange(); moved() }
  /// Several changes that are one step back.
  func keep(steps n: Int) { if past.count > n { past.removeLast(past.count - n) }; lastKind = "" }
  /// Several changes to the look of the same letters, as one step back.
  func change(_ l: [TextChange]) { let n = past.count; for c in l { change(c) }; keep(steps: n + 1) }
  var canGoBack: Bool { !past.isEmpty }; var canGoForward: Bool { !future.isEmpty }
  func back() { guard let m = past.popLast() else { NSSound.beep(); return }; future.append(moment); go(m) }
  func forward() { guard let m = future.popLast() else { NSSound.beep(); return }; past.append(moment); go(m) }
  /// Changes the look of the selected letters, or of all of the text when only the caret shows. `live` draws a colour that is still being picked. Lengths are as large as they are drawn.
  func change(_ c: TextChange, live: Bool = false) {
    if editor.tooSoon(c, [node].compactMap { $0 } + mates.map(\.node), quiet: live) { tell(); return }
    guard let g = editor.engine else { return }
    if live { if before == nil { before = model }; model = before! } else { if let b = before { model = b; before = nil }; note("") }
    let r = selection.isEmpty && !c.isParagraph ? c.isGap ? pair : nil : selection
    do { try g.sync { try g.scene.restyle(&model, r, c.written(at: node?.grown ?? 1)); if !live, !mates.isEmpty { spread(c, r, g.scene) } } } catch { NSSound.beep() }
    arrange(); if live { needsDisplay = true } else { moved() }
  }

  /// Goes back to how the letters were before a look was only shown.
  func unchange() { guard let b = before else { return }; model = b; before = nil; arrange(); needsDisplay = true }

  // MARK: Mouse
  override func mouseDown(with e: NSEvent) {
    let p = spot(e), c = editor.canvas, near = 6 / max(c.zoom, 0.001)
    guard box.insetBy(dx: -near, dy: -near).contains(p) else { finish()
      // A plain click on another text goes on typing there.
      let q = c.pagePoint(e); if e.clickCount == 1, e.modifierFlags.intersection([.shift, .command, .control, .option]).isEmpty, let n = c.hit(q, deep: true), n.p.type == "TEXT", n !== node { if !mates.isEmpty, mates.contains(where: { $0.node === n }), editor.editTexts(from: n, at: q) { return }; c.selected = n; c.onSelect(n); if c.onText(n, q) { return } }
      c.mouseDown(with: e); return }
    window?.makeFirstResponder(self); unmarkText(); lastKind = ""; goal = nil
    let i = layout.position(at: p), unit = e.clickCount
    if unit == 1 { to = i; if !e.modifierFlags.contains(.shift) { from = i }; moved() } else { let w = around(i, unit); from = w.lowerBound; to = w.upperBound; moved() }
    let start = selection
    while let n = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]), n.type != .leftMouseUp {
      let j = layout.position(at: spot(n)); if unit == 1 { to = j } else { let w = around(j, unit); if w.lowerBound < start.lowerBound { from = start.upperBound; to = w.lowerBound } else { from = start.lowerBound; to = max(w.upperBound, start.upperBound) } }; moved() }
  }
  override func mouseDragged(with e: NSEvent) {}
  override func mouseUp(with e: NSEvent) {}
  override func menu(for e: NSEvent) -> NSMenu? { nil }
  override func rightMouseDown(with e: NSEvent) {
    guard box.contains(spot(e)) else { finish(); editor.canvas.rightMouseDown(with: e); return }
    let i = layout.position(at: spot(e)); var words: [MenuEntry] = []
    if selection.isEmpty || !(selection.lowerBound...selection.upperBound).contains(i) || spelling?.word(at: i) == selection, let r = spelling?.word(at: i), let l = spelling?.guesses(r) {
      from = r.lowerBound; to = r.upperBound; moved(); words = l.isEmpty ? [MenuEntry("No suggestions", enabled: false)] : l.map { s in MenuEntry(s) { [weak self] in self?.correct(r, s) } }
      words += [.separator, MenuEntry("Add to dictionary") { [weak self] in self?.spelling?.learn(r) }, .separator] }
    let some = !selection.isEmpty
    ContextMenu.show(words + [MenuEntry("Cut", shortcut: "⌘X", enabled: some) { [weak self] in self?.cut(nil) }, MenuEntry("Copy", shortcut: "⌘C", enabled: some) { [weak self] in self?.copy(nil) }, MenuEntry("Paste", shortcut: "⌘V", enabled: Self.board.string(forType: .string) != nil || editor.canPaste) { [weak self] in self?.paste(nil) }, .separator, MenuEntry("Select all", shortcut: "⌘A") { [weak self] in self?.selectAll(nil) }], at: e, in: self)
  }
  /// The word or paragraph around a place.
  private func around(_ i: Int, _ clicks: Int) -> Range<Int> {
    let c = model.chars; guard !c.isEmpty else { return 0..<0 }
    if clicks > 2 { let a = c[..<i].lastIndex(of: "\n").map { $0 + 1 } ?? 0, b = c[i...].firstIndex(of: "\n") ?? c.count; return a..<b }
    let s = NSAttributedString(string: model.text), r = s.doubleClick(at: min(wide(i), s.length - 1)); return narrow(r.location)..<narrow(r.location + r.length)
  }

  // MARK: Keys
  override func keyDown(with e: NSEvent) { if deeper(e) || nudged(e) { return }; if e.keyCode == 36, e.modifierFlags.contains(.command) { finish() } else { NSCursor.setHiddenUntilMouseMoves(true); interpretKeyEvents([e]) } }
  override func performKeyEquivalent(with e: NSEvent) -> Bool {
    if nudged(e) { return true }
    if window?.firstResponder === self, e.keyCode == 30, e.modifierFlags.intersection([.command, .option, .control, .shift]) == .control { if model.list(selection) != 0 { change(.indent(1)) }; return true }
    let f = e.modifierFlags.intersection([.command, .option, .control, .shift]); if window?.firstResponder === self, f.contains(.option), !f.contains(.command), !f.contains(.control) { keyDown(with: e); return true }     // accents
    if window?.firstResponder === self, f == [.command, .shift], shortcut(e) { return true }
    guard window?.firstResponder === self, e.modifierFlags.intersection([.command, .option, .control, .shift]) == .command else { return super.performKeyEquivalent(with: e) }
    switch e.charactersIgnoringModifiers { case "a": selectAll(nil); case "b": bold(); case "i": bold(italic: true); case "u": toggle(1)
      // One level deeper in a list, or back: https://help.figma.com/hc/en-us/articles/360040449773. Elsewhere these keys would move the layer and end the typing.
      case "]": if model.list(selection) != 0 { change(.indent(1)) }; case "[": if model.list(selection) != 0 { change(.indent(-1)) }
      default: return super.performKeyEquivalent(with: e) }
    return true
  }
  private func bold(italic: Bool = false) {
    if let s = model.looks(selection).first, Fonts.toggled(s, italic: italic) != nil { change(.emphasis(italic: italic, on: !Fonts.has(s, italic: italic))) } else { NSSound.beep() }
  }
  override func selectAll(_ x: Any?) { from = 0; to = model.chars.count; moved() }
  /// The test driver has its own, so it never replaces what the user copied.
  static let board = ProcessInfo.processInfo.environment["TERN_DRIVE"] == nil ? NSPasteboard.general : NSPasteboard(name: .init("tern.test." + (ProcessInfo.processInfo.environment["TERN_SETTINGS"] ?? "")))
  private var picked: String { var s = String.UnicodeScalarView(); s.append(contentsOf: model.chars[selection]); return String(s) }
  @objc func copy(_ x: Any?) { guard !selection.isEmpty else { return }; Self.board.clearContents(); Self.board.setString(picked, forType: .string); keepLook() }
  @objc func cut(_ x: Any?) { guard !selection.isEmpty else { return }; copy(x); put("", in: selection, "") }
  @objc func paste(_ x: Any?) {
    // A picture or layers can't stand between letters: typing ends, and they land as always.
    guard let s = Self.board.string(forType: .string) else { if editor.canPaste { let e = editor; finish(); e.paste(x) }; return }
    if x as? NSString != "plain", !selection.isEmpty, URL(string: s.trimmingCharacters(in: .whitespacesAndNewlines))?.scheme?.lowercased() == LayerLink.scheme { if let c = editor.link(typed: s) { change(c) }; return }
    if x as? NSString != "plain", TextModel.isAddress(s) {
      let to = s.trimmingCharacters(in: .whitespacesAndNewlines); if !selection.isEmpty { change(.link(.web(to))); return }
      // The same address once more turns the one just pasted into a link.
      if let r = fresh, r.upperBound == self.to, r.upperBound <= model.chars.count, String(String.UnicodeScalarView(model.chars[r])) == to { from = r.lowerBound; self.to = r.upperBound; change(.link(.web(to))); from = self.to; moved(); return }
      let a = self.to; if !pasteWords() { put(to, in: selection, "") }; fresh = a..<self.to; return }
    if x as? NSString != "plain", pasteWords() { return }
    let t = s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").replacingOccurrences(of: "\u{2028}", with: "\n").replacingOccurrences(of: "\u{2029}", with: "\n")
    put(String(String.UnicodeScalarView(t.unicodeScalars.filter { $0 == "\n" || $0 == "\t" || $0.value >= 32 && $0.value != 127 })), in: selection, "")
  }
  /// The address that was pasted last, while it is untouched.
  private var fresh: Range<Int>?
  /// One letter as people see it may be several characters: accents, flags, families.
  func beside(_ i: Int, _ way: Int) -> Int {
    let c = model.chars; if way > 0 ? i >= c.count : i <= 0 { return i }
    if c[way > 0 ? i : i - 1] == "\n" { return i + way }
    let a = c[..<i].lastIndex(of: "\n").map { $0 + 1 } ?? 0, b = c[i...].firstIndex(of: "\n") ?? c.count
    var s = String.UnicodeScalarView(); s.append(contentsOf: c[a..<b]); var at = a
    for ch in String(s) { let next = at + ch.unicodeScalars.count; if way > 0, at <= i, next > i { return next }; if way < 0, next >= i { return at }; at = next }
    return i + way
  }
  private func word(_ i: Int, _ way: Int) -> Int { let s = NSAttributedString(string: model.text); return narrow(s.nextWord(from: min(wide(i), s.length), forward: way > 0)) }
  private func move(_ i: Int, _ extend: Bool, keep: Bool = false) { to = i; if !extend { from = i }; if !keep { goal = nil }; lastKind = ""; moved() }
  private func level(_ way: Int, _ extend: Bool) {
    guard !layout.lines.isEmpty else { return }
    let i = !extend && !selection.isEmpty ? (way < 0 ? selection.lowerBound : selection.upperBound) : to, k = layout.line(of: i), x = goal ?? layout.caret(i).minX, n = k + way; goal = x
    if n < 0 { move(0, extend, keep: true) } else if n >= layout.lines.count { move(model.chars.count, extend, keep: true) } else { move(layout.position(at: CGPoint(x: x, y: layout.lines[n].top + layout.lines[n].height / 2)), extend, keep: true) }
  }
  private func edge(_ way: Int) -> Int { guard !layout.lines.isEmpty else { return 0 }; let l = layout.lines[layout.line(of: to)]; return way < 0 ? l.range.lowerBound : l.next == l.range.upperBound && l.next < model.chars.count ? max(l.range.lowerBound, l.next - 1) : l.range.upperBound }
  private func erase(to i: Int) { if selection.isEmpty { guard i != to else { return }; put("", in: min(i, to)..<max(i, to), "erase") } else { put("", in: selection, "") } }
  override func doCommand(by s: Selector) {
    var n = NSStringFromSelector(s); let ext = n.hasSuffix("AndModifySelection:"); if ext { n = String(n.dropLast(19)) + ":" }
    let some = !ext && !selection.isEmpty; if !ext, emoji?.takes(n) == true { return }
    switch n {
    case "moveLeft:", "moveBackward:": move(some ? selection.lowerBound : beside(to, -1), ext)
    case "moveRight:", "moveForward:": move(some ? selection.upperBound : beside(to, 1), ext)
    case "moveUp:": level(-1, ext)
    case "moveDown:": level(1, ext)
    case "moveWordLeft:", "moveWordBackward:": move(word(to, -1), ext)
    case "moveWordRight:", "moveWordForward:": move(word(to, 1), ext)
    case "moveToLeftEndOfLine:", "moveToBeginningOfLine:": move(edge(-1), ext)
    case "moveToRightEndOfLine:", "moveToEndOfLine:": move(edge(1), ext)
    case "moveToBeginningOfParagraph:": move(around(to, 3).lowerBound, ext)
    case "moveToEndOfParagraph:": move(around(to, 3).upperBound, ext)
    case "moveToBeginningOfDocument:", "scrollToBeginningOfDocument:": move(0, ext)
    case "moveToEndOfDocument:", "scrollToEndOfDocument:": move(model.chars.count, ext)
    case "deleteBackward:", "deleteBackwardByDecomposingPreviousCharacter:": if !leaveList(anywhere: false) { erase(to: beside(to, -1)); lookForEmoji() }
    case "deleteForward:": erase(to: beside(to, 1))
    case "deleteWordBackward:": erase(to: word(to, -1))
    case "deleteWordForward:": erase(to: word(to, 1))
    case "deleteToBeginningOfLine:", "deleteToBeginningOfParagraph:": erase(to: edge(-1))
    case "deleteToEndOfLine:", "deleteToEndOfParagraph:": erase(to: edge(1))
    case "insertNewline:", "insertLineBreak:", "insertNewlineIgnoringFieldEditor:": if !leaveList(anywhere: true) { put("\n", in: selection, "") }
    case "insertTab:", "insertTabIgnoringFieldEditor:": if selection.isEmpty, let r = spelling?.word(at: to), let s = spelling?.guesses(r).first { correct(r, s) } else if model.list(selection) != 0 { change(.indent(1)) } else { put("\t", in: selection, "") }
    case "insertBacktab:": if model.list(selection) != 0 { change(.indent(-1)) }
    case "cancelOperation:": finish()
    default: break }
  }

  // MARK: Text input. Input methods count UTF-16 units; the format counts Unicode scalars.
  private func wide(_ i: Int) -> Int { model.chars[..<min(i, model.chars.count)].reduce(0) { $0 + ($1.value > 0xFFFF ? 2 : 1) } }
  private func narrow(_ u: Int) -> Int { var k = 0, i = 0; while i < model.chars.count, k < u { k += model.chars[i].value > 0xFFFF ? 2 : 1; i += 1 }; return i }
  private func plain(_ s: Any) -> String { (s as? NSAttributedString)?.string ?? s as? String ?? "" }
  private func target(_ r: NSRange) -> Range<Int> { r.location != NSNotFound ? narrow(r.location)..<narrow(r.location + r.length) : marked ?? selection }
  func insertText(_ s: Any, replacementRange r: NSRange) {
    let t = plain(s).replacingOccurrences(of: "\r", with: "\n"), at = target(r); guard !t.unicodeScalars.contains(where: { $0.value < 32 && $0 != "\n" && $0 != "\t" || (0xF700...0xF8FF).contains($0.value) }) else { return }
    let dotted = dot; dot = false; if t == " ", dotted, marked == nil { return }     // "• " is one way to begin, like "- "
    let was = marked != nil; marked = nil; put(t, in: at, was ? "compose" : t == " " || !selection.isEmpty ? "" : "type"); if t == " " { lastKind = "type" }
    if !was, t == " " || t == "•", startList(t) { dot = t == "•"; return }
    // Undo gives back the letters as they were typed.
    if !was, t.unicodeScalars.count == 1, let s = model.sign(before: to) ?? (Prefs.smart ? model.smart(before: to) : nil) { put(s.sign, in: s.range, "") }
    if !was, t.unicodeScalars.count == 1 { lookForEmoji() }
  }
  func setMarkedText(_ s: Any, selectedRange q: NSRange, replacementRange r: NSRange) {
    let t = plain(s), at = target(r); put(t, in: at, "compose"); let n = t.unicodeScalars.count
    marked = n > 0 ? at.lowerBound..<(at.lowerBound + n) : nil
    if q.location != NSNotFound { let base = wide(at.lowerBound); from = narrow(base + q.location); to = narrow(base + q.location + q.length) }; moved()
  }
  func unmarkText() { if marked != nil { marked = nil; inputContext?.discardMarkedText(); needsDisplay = true } }
  func hasMarkedText() -> Bool { marked != nil }
  func selectedRange() -> NSRange { let a = wide(selection.lowerBound); return NSRange(location: a, length: wide(selection.upperBound) - a) }
  func markedRange() -> NSRange { marked.map { let a = wide($0.lowerBound); return NSRange(location: a, length: wide($0.upperBound) - a) } ?? NSRange(location: NSNotFound, length: 0) }
  func attributedSubstring(forProposedRange r: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? {
    let s = NSAttributedString(string: model.text), q = NSIntersectionRange(r, NSRange(location: 0, length: s.length)); guard q.length > 0 else { return nil }; actualRange?.pointee = q; return s.attributedSubstring(from: q) }
  func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }
  /// Where the selected letters are, for a window about them.
  var chosenBox: NSRect { (selection.isEmpty ? [layout.caret(to)] : layout.boxes(selection)).reduce(CGRect.null) { $0.union($1) }.applying(onView) }
  /// With only the caret in a link, all of that link.
  func choose(_ r: Range<Int>) { from = min(r.lowerBound, model.chars.count); to = min(r.upperBound, model.chars.count); moved() }
  /// The pointer moved over the text, at this place in the window.
  func pointed(_ at: NSPoint) {
    guard !over, card != nil || layout.hasLinks else { return }; let v = convert(at, from: nil), q = v.applying(onView.inverted()); if let c = card, !c.isHidden, c.frame.insetBy(dx: -3, dy: -3).contains(v) { c.stay(); return }
    guard let g = editor.engine, let s = g.quick({ g.scene.linkSpots(layout) })?.first(where: { $0.box.contains(q) }), let r = model.linked(at: layout.position(at: q)) else { card?.leave(); return }
    if card == nil { let c = LinkCard(self); addSubview(c); card = c }; card?.show(s, r, at: s.box.applying(onView)) }
  func pickLink() { if selection.isEmpty, let r = model.linked(at: to) { from = r.lowerBound; to = r.upperBound; moved() } }
  func firstRect(forCharacterRange r: NSRange, actualRange: NSRangePointer?) -> NSRect { window?.convertToScreen(convert(layout.caret(narrow(r.location)).applying(onView), to: nil)) ?? .zero }
  func characterIndex(for p: NSPoint) -> Int { guard let w = window else { return NSNotFound }; return wide(layout.position(at: convert(w.convertPoint(fromScreen: p), from: nil).applying(onView.inverted()))) }
}

extension TextChange { /// For whole paragraphs: with only a caret it is about the one the caret is in.
  var isParagraph: Bool { switch self { case .list, .listFrom, .bare, .indent, .side: return true; default: return false } } }
extension TextEditing {
  /// Other letters in the text, as one step back. `f` says where the caret goes and what came into the file. False when it couldn't be done.
  func exchange(_ f: (Scene, inout TextModel) throws -> (end: Int, came: Step?)) -> Bool {
    guard let g = editor.engine else { return false }; var m = model; guard let q = try? g.sync({ try f(g.scene, &m) }) else { return false }
    note(""); marked = nil; model = m; if let s = q.came { arrived.append(s) }; from = q.end; to = q.end; goal = nil; reworded = true; arrange(); moved(); return true }
  /// Any other change to the text or the selected letters, as one step back.
  func alter(_ f: (Scene, inout TextModel, Range<Int>?) throws -> Void) {
    guard let g = editor.engine else { return }; note(""); var m = model
    do { try g.sync { try f(g.scene, &m, selection.isEmpty ? nil : selection) } } catch { if let r = error as? Refusal { editor.say(r) } else { NSSound.beep() }; return }
    model = m; arrange(); moved() }
  private func toggle(_ line: Int) { change(.decoration(model.looks(selection.isEmpty ? nil : selection).allSatisfy { $0.decoration == line } ? 0 : line)) }
  private func shortcut(_ e: NSEvent) -> Bool {
    func list(_ k: Int) { change(.list(model.list(selection) == k ? 0 : k)) }
    switch e.keyCode { case 7: toggle(2); case 26: list(1); case 28: list(2); case 9: paste("plain" as NSString); case 32: editor.linkBox(); default: return false }; return true }   // X, 7, 8, V and U
  /// Return on an empty item, or Backspace before its first letter, ends the list there.
  private func leaveList(anywhere: Bool) -> Bool {
    guard selection.isEmpty else { return false }; let p = around(to, 3), list = model.list(selection) != 0; guard list || !anywhere && model.level(selection) > 0 else { return false }
    guard anywhere ? p.isEmpty : to == p.lowerBound else { return false }; change(anywhere || !list ? .indent(-1) : .bare); return true }
  /// "- ", "1. " or "1) " at the start of a paragraph begins a list, and so does the dot of Option 8 alone. A numbered one starts with the number that was typed.
  /// One undo step, which gives back what was typed.
  private func startList(_ t: String) -> Bool {
    guard selection.isEmpty, model.list(selection) == 0 else { return false }; let p = around(to, 3); guard to > p.lowerBound, to - p.lowerBound < 8 else { return false }
    let s = String(String.UnicodeScalarView(model.chars[p.lowerBound..<(t == " " ? to - 1 : to)])); guard t == " " || s == "•", let l = TextModel.listStart(s) else { return false }
    let steps = past.count; put("", in: p.lowerBound..<to, ""); change(.list(l.kind)); if l.from != 1 { change(.listFrom(l.from)) }; keep(steps: steps + 1); return true }
}

extension Editor {
  /// Opens a text layer for typing. True if the click was for the text, even if a font has to be chosen first.
  func editText(_ n: Node, at p: CGPoint? = nil) -> Bool {
    Later.now("panel", of: self); guard let g = engine, let parent = n.parent, let root, !handover.inspecting else { return false }
    if let why = g.sync({ g.scene.closed(n) }) { Toast.show(why, .info, in: root); return true }
    if n.isPathText { say(Refusal("Text on a path can't be edited yet")); return true }
    guard let m = try? g.sync({ try g.scene.textModel(n) }) else { NSSound.beep(); return false }
    if let why = m.untouchable { Toast.show(why, .info, in: root); return true }
    func start(_ m2: TextModel) { endTrial(); let t0 = CACurrentMediaTime(); defer { Self.cost = (CACurrentMediaTime() - t0) * 1000 }; guard let t = TextEditing(self, n, in: parent, m2, first: m, at: n.toPage) else { NSSound.beep(); return }
      if !m.missingFonts.isEmpty { textPanel?.removeFromSuperview(); put(TextPanel(self, n, m2)) }; t.begin(at: p) }
    if m.missingFonts.isEmpty { start(m); return true }
    let r = n.pageFrame, c = canvas, spot = NSRect(x: (r.minX - c.origin.x) * c.zoom, y: (r.minY - c.origin.y) * c.zoom, width: r.width * c.zoom, height: r.height * c.zoom).intersection(c.bounds)
    FontChoice.ask(m, from: spot.isNull ? NSRect(x: c.bounds.midX, y: c.bounds.midY, width: 1, height: 1) : spot, in: c, self) { [weak self] family in
      guard let self else { return }; var q = m; if let family { try? g.sync { try g.scene.restyle(&q, nil, .replaceMissing(family)) } }
      if q.missingFonts.isEmpty { start(q) } }
    return true
  }
  func newText(_ f: CGRect, _ parent: Node) {
    tool(); var m = TextModel(); m.base = TextPanel.lastStyle; if !TextPanel.inked, let g = engine { m.base.color = g.sync { g.scene.ink(on: parent) } }; let l = m.base.size * 1.2
    let drawn = f.width >= 4, o = drawn ? f.origin : CGPoint(x: f.minX, y: (f.minY - l / 2).rounded())
    // "This creates a layer with text resizing set to Fixed size": https://help.figma.com/hc/en-us/articles/360039956434. One that is only wide holds a line.
    m.autoSize = drawn ? 0 : 1; m.box = CGSize(width: f.width, height: f.height >= 4 ? f.height : l.rounded()); m.alignH = lastAlignment
    canvas.selected = nil; reveal(nil); fill(nil); TextEditing.beneath = canvas.drawnOver
    guard let t = TextEditing(self, nil, in: parent, m, first: m, at: CGAffineTransform(translationX: o.x, y: o.y)) else { NSSound.beep(); return }
    // There is no layer yet, so only the text settings show.
    for g in groups { g.isHidden = g !== extra }
    inspector.clear(); clearPanel(); put(TextPanel(self, nil, m)); t.begin(at: nil)
  }
  func addText(_ m: TextModel, in parent: Node, at o: CGPoint, from p: CGPoint? = nil, along: [Step] = []) {
    TextPanel.lastStyle = m.base
    land(in: parent, at: p) { g in var n: Node!; let s = try g.scene.recorded { g.scene.take(along); n = try g.scene.createText(m, in: parent, at: o); try rise(n, g, over: TextEditing.beneath) }; return (s, [n]) }; TextEditing.beneath = []
  }
  /// One change to a text layer, as one undo step.
  func changeText(_ n: Node, _ f: (Scene) throws -> Void) {
    guard let root else { return }
    let wasCut = cut(n) != nil, t0 = CACurrentMediaTime(); defer { Self.cost = (CACurrentMediaTime() - t0) * 1000 }
    act(on: [n]) { g in do { let s = try g.scene.changeText(n, f); if let m = try? g.scene.textModel(n) { TextPanel.lastStyle = m.base }; Self.wrote = (CACurrentMediaTime() - t0) * 1000; return (s, nil) } catch let r as Refusal { throw r } catch { throw Refusal("This text couldn't be changed") } }
    // Frames of a set size don't grow, so say when part of the text disappears.
    if !wasCut, let p = cut(n) { Toast.show("Part of this text is hidden: \(p.p.name ?? "its frame") is too small", .info, in: root) }
  }
  /// The nearest frame that hides part of a layer.
  private func cut(_ n: Node) -> Node? {
    let r = n.pageFrame.insetBy(dx: 0.5, dy: 0.5); var up = n.parent
    while let p = up, p.p.type != "CANVAS" { if p.clips, !p.pageFrame.contains(r) { return p }; up = p.parent }; return nil
  }
  /// Milliseconds the last change held the main thread, for the test driver.
  static var cost = 0.0, wrote = 0.0
  func put(_ p: TextPanel) { textPanel = p; extra.insertArrangedSubview(p, at: 0); p.widthAnchor.constraint(equalTo: extra.widthAnchor).isActive = true }
  /// The same for several texts.
  func showTexts(_ l: [Node]) {
    canvas.textBox = nil; textPanel = nil
    // With other layers among them the settings are there too, and only change the texts.
    let all = l.count, l = l.filter { $0.p.type == "TEXT" }; guard l.count <= 500, !l.isEmpty, let g = engine, let m = g.sync({ () -> [TextModel]? in guard l.allSatisfy({ g.scene.closed($0) == nil }) else { return nil }; return try? l.map(g.scene.textModel) }), !m.isEmpty else { return }
    let p = TextPanel(self, nil, m[0], crowd: Array(zip(l, m))); put(p); if l.count == all { inspector.words = TextWords(self, Array(zip(l, m)), on: p.targets != nil) } }
  /// Shows the text settings of a layer. False if it is not a text layer, or one that can only be viewed.
  func showText(_ n: Node) -> Bool {
    canvas.textBox = nil; textPanel = nil
    guard n.p.type == "TEXT", let g = engine, g.sync({ g.scene.closed(n) }) == nil, let m = try? g.sync({ try g.scene.textModel(n) }) else { return false }
    // Its size can be typed as well as pulled.
    if m.untouchable == nil, m.missingFonts.isEmpty { canvas.textBox = n; for k in ["Width", "Height"] { fields[k]?.isEnabled = canvas.canResize(n) } }
    let p = TextPanel(self, n, m), w = TextWords(self, [(n, m)], on: p.targets != nil); put(p); p.told = { [weak w] m in w?.tell([m]) }; inspector.words = w; return true
  }
}

// For the test driver
extension Editor {
  func textReport() -> String {
    if let t = texting { return "text: \(String(format: "%.1f", Self.cost)) ms typing \(t.model.text.debugDescription) selected \(t.selection) looks \(t.model.looks(t.selection).map { "\($0.fontName) \($0.size)" })" }
    guard let n = canvas.selected, let g = engine, let m = try? g.sync({ try g.scene.textModel(n) }) else { return "text: none" }
    return "text: \(String(format: "%.1f", Self.cost)) ms (writing \(String(format: "%.1f", Self.wrote))) #\(n.index) \(m.text.debugDescription) name \((n.p.name ?? "").debugDescription) glyphs \(n.p.glyphs?.count ?? -1) size \(n.p.size ?? .zero) at \(n.p.transform?.tx ?? 0),\(n.p.transform?.ty ?? 0) looks \(m.looks(nil).map { "\($0.fontName) \($0.size)" }) undo \(undo.canUndo) typing over"
  }
  /// Selects a layer by its number in the file and shows it. True once its page is open.
  func seek(_ i: Int) -> Bool {
    guard let g = engine else { return false }
    let path: [Int] = g.sync { var out = [i], up = g.scene.heads[i].parent; while let k = g.scene.index(up), !g.scene.pages.contains(k) { out.insert(k, at: 0); up = g.scene.heads[k].parent }; if let k = g.scene.index(up) { out.insert(k, at: 0) }; return out }
    if let page = g.scene.pages.firstIndex(of: path[0]), page != pageIndex { complete = false; changePage(page); return false }
    guard complete, var n = canvas.page else { return false }
    for k in path.dropFirst() { guard let next = kids(n).first(where: { $0.index == k }) else { return false }; n = next }
    canvas.selected = n; reveal(n); fill(n); canvas.fit(n.pageFrame.insetBy(dx: -80, dy: -80)); return true
  }
}
