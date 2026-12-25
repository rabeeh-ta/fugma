import AppKit
import FigCodec

/// The pictures and icons of what is selected, to download one by one. The last section of Inspect before the export settings.
/// Gathered beside the window, so selecting never waits for it.
final class AssetList {
  private unowned let home: Handover; private var editor: Editor { home.editor }
  static let few = 8, most = 60
  private(set) var survey: AssetSurvey?, box: Group?, all = false; private var shownFor: [ObjectIdentifier] = [], turn: Turn?
  private final class Turn: @unchecked Sendable { var over = false }
  init(_ h: Handover) { home = h }

  func clear() { turn?.over = true; turn = nil; _ = editor.helpers.turn("assets") }
  func fill(_ l: [Node]) {
    let ids = l.map(ObjectIdentifier.init), old = ids == shownFor ? box : nil; if ids != shownFor { all = false }; shownFor = ids; clear(); guard !l.isEmpty else { return }
    box = old; survey = nil; if let old { home.add(old) }     // the last list stays until the new one is there, or the panel would jump
    let icons = Prefs.icons; editor.helpers.beside("assets", after: 0.1, { g, pause in g.scene.assets(in: l, g.archive, icons: icons, pause) }) { [weak self] s in
      guard let self, self.home.inspecting, self.editor.picked.elementsEqual(l, by: ===) else { return }; self.survey = s; self.show() } }
  private func show() {
    guard let s = survey else { return }
    // Only when the keyboard is in this list. Giving it back to a field elsewhere would end what is being typed there.
    let at = (editor.window.firstResponder as? NSView).flatMap { v in box.map { v.isDescendant(of: $0) } } == true ? editor.focused(in: home.panel) : nil; box?.removeFromSuperview(); box = nil; guard !s.list.isEmpty || s.cut else { return }; let n = s.list.count, l = s.list.prefix(all ? Self.most : Self.few), rows = l.map { AssetRow($0, editor) }; var out: [NSView] = rows
    if n > Self.few { out.append(Button(all ? "Show fewer" : n > Self.most ? "Show the first \(Self.most) of \(n.formatted())" : "Show all \(n)", .ghost, size: .compact, help: "Pictures and icons in the selection") { [weak self] in guard let self else { return }; self.all.toggle(); self.show() }) }
    if s.cut { let t = label("Only the first 20,000 layers are looked at.", 11); t.lineBreakMode = .byWordWrapping; t.maximumNumberOfLines = 0; t.preferredMaxLayoutWidth = 208; out.append(t) }
    let g = Group("Assets", out); g.stretch { $0 is AssetRow }; g.spacing = 4; g.setCustomSpacing(6, after: g.arrangedSubviews[0]); box = g; home.add(g); draw(rows); editor.focus(at, in: home.panel) }
  /// Small pictures of the icons, one after the other on another thread.
  private func draw(_ rows: [AssetRow]) {
    turn?.over = true; let t = Turn(), l = rows.filter { $0.asset.picture == nil }; turn = t; guard !l.isEmpty, let g = editor.engine else { return }; let k = editor.window.backingScaleFactor, work = l.map { ($0, $0.asset.node) }
    DispatchQueue.global(qos: .utility).async {
      let p = Painter(g.scene, g.archive), z = AssetRow.side * k; for (row, n) in work { if t.over { return }
        let im = g.shared { pause in p.preview(n, ExportSpec(.png), in: CGSize(width: z, height: z)) { _ = pause(); return !t.over } }; DispatchQueue.main.async { if !t.over { row.picture = im } } } } }
}

/// One picture or icon. The controls come with the pointer or the keyboard.
final class AssetRow: NSView {
  static let side: CGFloat = 32
  let asset: Asset; private unowned let editor: Editor; var picture: CGImage? { didSet { needsDisplay = true } }
  private var hovering = false { didSet { if hovering != oldValue { light() } } }; private let acts = NSStackView(); private var watch: NSObjectProtocol?
  override var isFlipped: Bool { true }
  override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 40) }
  private var title: String { asset.name.isEmpty ? (asset.picture == nil ? "Icon" : "Image") : asset.name }
  private static func key(_ icon: Bool) -> String { icon ? "assetIcon" : "assetPicture" }
  /// The kind of file, one for icons and one for pictures, as it was last chosen.
  static func format(icon: Bool) -> ExportSpec.Format { Share.store.string(forKey: key(icon)).flatMap(ExportSpec.Format.init) ?? (icon ? .svg : .png) }
  init(_ a: Asset, _ e: Editor) {
    asset = a; editor = e; super.init(frame: .zero); setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel(title); toolTip = a.uses > 1 ? "\(title), used \(a.uses.formatted()) times" : title; let icon = a.picture == nil
    let kind = WordMenu(Self.format(icon: icon).rawValue, help: icon ? "File format" : "Image export settings") { ExportSpec.Format.allCases.map { f in MenuEntry(f.rawValue, checked: f == Self.format(icon: icon)) { [weak e] in Share.store.set(f.rawValue, forKey: Self.key(icon)); e?.handover.renewAssets() } } }
    weak var b: Button?; let get = Button("", icon: "square.and.arrow.down", .ghost, help: icon ? "Download" : "Export") { [weak self] in guard let self else { return }; if icon { self.layer() } else if let b { MenuList.show(self.ways, from: b.bounds, in: b) } }; b = get
    for v in [kind, get] { acts.addArrangedSubview(v) }; acts.spacing = 8; acts.translatesAutoresizingMaskIntoConstraints = false; addSubview(acts); NSLayoutConstraint.activate([acts.trailingAnchor.constraint(equalTo: trailingAnchor), acts.centerYAnchor.constraint(equalTo: centerYAnchor)]); acts.alphaValue = 0
    setContentHuggingPriority(.defaultLow, for: .horizontal) }
  required init?(coder: NSCoder) { nil }
  deinit { watch.map(NotificationCenter.default.removeObserver) }
  private var ways: [MenuEntry] {
    var source = MenuEntry("Source image file", enabled: !asset.missing) { [weak self] in if let self, let h = self.asset.picture { self.editor.shareOut.start(source: h, name: self.title) } }
    source.help = asset.missing ? "The picture isn’t in this file" : "The picture as it was added, in its full size"; var own = MenuEntry("Layer export") { [weak self] in self?.layer() }; own.help = "As the layer shows it, in the size it has now"; return [source, own] }
  private func layer() { editor.shareOut.start([(asset.node, [ExportSpec(Self.format(icon: asset.picture == nil))])]) }
  /// Shown while the pointer is on the row, a control in it has the keyboard, or its menu is open.
  private func light() {
    let f = window?.firstResponder as? NSView, on = hovering || f?.isDescendant(of: acts) == true || acts.arrangedSubviews.contains { ($0 as? Control)?.openMenu != nil }; if (acts.alphaValue == 1) != on { acts.alphaValue = on ? 1 : 0; needsDisplay = true } }
  override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); watch.map(NotificationCenter.default.removeObserver); watch = window.map { NotificationCenter.default.addObserver(forName: NSWindow.didUpdateNotification, object: $0, queue: .main) { [weak self] _ in self?.light() } }; if window == nil { hovering = false } }
  override func updateTrackingAreas() { trackingAreas.forEach(removeTrackingArea); addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self)); super.updateTrackingAreas() }
  override func mouseEntered(with e: NSEvent) { hovering = true }
  override func mouseExited(with e: NSEvent) { hovering = false }
  /// For the test driver and the pictures of it.
  func press() { _ = acts.arrangedSubviews.last?.accessibilityPerformPress() }
  func hover(_ on: Bool) { hovering = on }
  override func draw(_ r: NSRect) {
    if acts.alphaValue == 1 { UI.field.setFill(); NSBezierPath(roundedRect: bounds.insetBy(dx: -4, dy: 0), xRadius: UI.radius, yRadius: UI.radius).fill() }
    let q = NSRect(x: 0, y: 4, width: Self.side, height: Self.side), o = NSBezierPath(roundedRect: q, xRadius: 4, yRadius: 4)
    if let h = asset.picture { editor.pictureSample(h, q) { [weak self] in self?.needsDisplay = true } } else { Checker.draw(under: .clear, o, q); if let im = picture, let c = NSGraphicsContext.current?.cgContext { let k = min(1, min(q.width / CGFloat(im.width), q.height / CGFloat(im.height)) * (window?.backingScaleFactor ?? 2)) / (window?.backingScaleFactor ?? 2), w = CGFloat(im.width) * k, t = CGFloat(im.height) * k
      c.saveGState(); o.addClip(); c.translateBy(x: q.midX - w / 2, y: q.midY + t / 2); c.scaleBy(x: 1, y: -1); c.draw(im, in: CGRect(x: 0, y: 0, width: w, height: t)); c.restoreGState() }; UI.lineHover.setStroke(); o.lineWidth = 1; o.stroke() }
    let cut = NSMutableParagraphStyle(); cut.lineBreakMode = .byTruncatingTail; let wide = (acts.alphaValue == 1 ? acts.frame.minX - 8 : bounds.width) - 42
    NSAttributedString(string: title, attributes: [.font: UI.font(), .foregroundColor: UI.ink, .paragraphStyle: cut]).draw(in: NSRect(x: 42, y: asset.missing ? 5 : 13, width: wide, height: 15))
    if asset.missing { NSAttributedString(string: "Picture not in this file", attributes: [.font: UI.font(), .foregroundColor: UI.dim, .paragraphStyle: cut]).draw(in: NSRect(x: 42, y: 20, width: wide, height: 15)) } }
}

extension Handover {
  /// The kind of file changed: the rows say it anew.
  func renewAssets() { if let l = Optional(editor.picked), inspecting { assets.fill(l) } }
}
extension Editor {
  @objc func flipIcons() { Prefs.icons.toggle(); if handover.inspecting { handover.assets.fill(picked) }; if let r = root { Toast.show(Prefs.icons ? "Icons are detected" : "Icons are not detected", .info, in: r) } }
}
extension Group {
  /// Rows that bring their own buttons at the end are as wide as the group.
  func stretch(less: CGFloat = 0, _ which: (NSView) -> Bool) { for c in constraints where c.firstAttribute == .width && c.secondItem === self { if let v = c.firstItem as? NSView, which(v) { c.constant = -Self.left - Self.right - less } } }
}
