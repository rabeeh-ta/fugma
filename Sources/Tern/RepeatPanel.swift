import AppKit
import FigCodec

/// Layers shown several times, around a middle or in a line.
extension Editor {
  private func repeated(_ f: (inout Copies) -> Void) { if multi.stops() { return }; var c = Copies(); f(&c); act { g in let r = try g.scene.repeated(picked, c); return (r.0, [r.1]) } }
  @objc func repeatAround() { repeated { $0.radial = true; $0.count = 6 } }
  @objc func repeatAcross() { repeated { $0.count = 3 } }
  @objc func repeatDown() { repeated { $0.count = 3; $0.axis = 1 } }
  @objc func applyRepeats() { if multi.stops() { return }; actEach { [self] g in try g.scene.applyCopies(picked) } }
  func repeatMenu(_ m: NSMenu) { m.addItem(.separator()); for (t, a) in [("Radial repeat", #selector(repeatAround)), ("Linear repeat, horizontal", #selector(repeatAcross)), ("Linear repeat, vertical", #selector(repeatDown))] { m.addItem(withTitle: t, action: a, keyEquivalent: "").target = self }; m.addItem(withTitle: "Apply transforms to selection", action: #selector(applyRepeats), keyEquivalent: "").target = self }
  func showRepeat(_ n: Node) {
    guard n.p.type == "TRANSFORM", !n.insideInstance, let l = n.p.copies, !l.isEmpty else { return }
    func add(_ v: [NSView]) { let g = Group("Repeat", v); extra.addArrangedSubview(g); g.widthAnchor.constraint(equalTo: extra.widthAnchor).isActive = true }
    let layers = Button("Apply transforms to selection", .secondary, help: "Make a layer of every copy") { [weak self] in self?.applyRepeats() }
    guard l.count == 1, l[0].kind == 0, !l[0].relative, l[0].axis < 2 else { let t = NSTextField(wrappingLabelWithString: "This group repeats in a way that can be seen but not changed here."); t.font = UI.font(11); t.textColor = UI.dim; add([t, layers]); return }
    let c = l[0], far = c.step.x
    func set(_ f: @escaping (inout Copies) -> Void) { var x = c; f(&x); act { g in (try g.scene.change(n, repeat: x), nil) } }
    func place(_ x: inout Copies, _ v: CGFloat) { x.step = CGPoint(x: v, y: 0) }
    let way = Segmented([.init("Around", help: "On a circle"), .init("Across", help: "In a row"), .init("Down", help: "In a column")], index: c.radial ? 0 : c.axis == 1 ? 2 : 1, help: "How the copies are placed"); way.pick = { i in set { $0.radial = i == 0; $0.axis = i == 2 ? 1 : 0; place(&$0, abs(far)) } }
    func number(_ t: String, _ v: CGFloat, _ r: ClosedRange<Double>, _ help: String, _ f: @escaping (inout Copies, CGFloat) -> Void) -> Field { let q = Field(t, range: r, help: help); q.value = Field.text(Double(v)); q.commit = { if let v = Double($0) { set { f(&$0, CGFloat(v)) } } }; q.scrubbed = { v in set { f(&$0, CGFloat(v)) } }; return q }
    let turn = Toggle("First one on top", isOn: c.backwards, help: "Which copy lies over the others"); turn.changed = { on in set { $0.backwards = on } }
    add([way, Group.pair(number("N", CGFloat(c.count), 1...200, "How many") { $0.count = Int($1.rounded()) }, number("D", far, -10000...10000, c.radial ? "Width of the circle" : "From one copy to the next") { place(&$0, $1) }), turn, layers]) }
}
