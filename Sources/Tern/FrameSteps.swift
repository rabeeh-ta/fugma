import AppKit
import FigCodec

/// In Dev Mode, with a frame of the page selected: an arrow at each side of the canvas leads to the frame before or after it, as ← and → do.
/// https://help.figma.com/hc/en-us/articles/15023152204951
final class FrameSteps {
  private unowned let editor: Editor; private var cards: [StepCard] = []; private weak var shown: Node?
  init(_ e: Editor) { editor = e }

  /// Shows the arrows for what is selected now, or puts them away.
  func follow() {
    guard editor.ready, editor.handover.inspecting, editor.focusBoard.view == nil, editor.readyBoard.view == nil, editor.browser.showing == nil, let n = editor.chosenScreen, let p = editor.canvas.page, let l = editor.engine?.peek({ Browser.screens(p, $0) }), l.count > 1, case let way = Session.path(n), let i = l.firstIndex(where: { $0.path == way }) else { hide(); return }
    if cards.isEmpty { make() }; shown = n; let side: CGFloat = editor.extras.rulers ? ExtrasView.thick : 0
    for (c, on) in zip(cards, [i > 0, i < l.count - 1]) { c.button.isEnabled = on; c.isHidden = false }; cards[0].edge?.constant = 12 + side }
  /// Runs with everything drawn over the canvas: the arrows go when no frame is selected any more. Those of another frame follow a moment later.
  func check() { if let n = shown, editor.canvas.only != nil || editor.canvas.selected !== n && editor.chosenScreen == nil { hide() } }
  private func hide() { shown = nil; for c in cards where !c.isHidden { c.isHidden = true } }
  private func make() {
    guard let root = editor.root else { return }; let c = editor.canvas
    cards = [("chevron.left", "Previous frame (←)", -1), ("chevron.right", "Next frame (→)", 1)].map { i, t, d in StepCard(i, t, c) { [weak self] in self?.editor.browser.screen(d) } }
    for v in cards { v.translatesAutoresizingMaskIntoConstraints = false; root.addSubview(v); v.centerYAnchor.constraint(equalTo: c.centerYAnchor).isActive = true }
    cards[0].edge = cards[0].leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 12); cards[1].edge = cards[1].trailingAnchor.constraint(equalTo: c.trailingAnchor, constant: -12); cards.forEach { $0.edge?.isActive = true } }
  func covers(_ p: NSPoint) -> Bool { cards.contains { !$0.isHidden && $0.bounds.contains($0.convert(p, from: nil)) } }
  /// For the test driver: which of the two are there, and which can be pressed.
  var report: String { cards.isEmpty || cards[0].isHidden ? "no arrows" : "arrows: " + zip(["back", "on"], cards).map { $0 + ($1.button.isEnabled ? "" : " (off)") }.joined(separator: ", ") }
  func press(_ i: Int) { if cards.indices.contains(i), !cards[i].isHidden { _ = cards[i].button.accessibilityPerformPress() } }
}

/// One arrow on a card of its own. Scrolling over it goes on to the design.
private final class StepCard: FloatingCard {
  let button: Button; var edge: NSLayoutConstraint?; private weak var canvas: Canvas?
  init(_ icon: String, _ help: String, _ c: Canvas, _ run: @escaping () -> Void) {
    button = Button("", icon: icon, .ghost, size: .large, help: help, run: run); canvas = c; super.init(); button.translatesAutoresizingMaskIntoConstraints = false; addSubview(button)
    NSLayoutConstraint.activate([button.widthAnchor.constraint(equalToConstant: 32), button.topAnchor.constraint(equalTo: topAnchor, constant: 4), button.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4), button.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4), button.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4)]) }
  required init?(coder: NSCoder) { nil }
  override func scrollWheel(with e: NSEvent) { canvas?.scrollWheel(with: e) }
  override func magnify(with e: NSEvent) { canvas?.magnify(with: e) }
}
