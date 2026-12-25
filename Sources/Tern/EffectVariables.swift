import AppKit
import FigCodec

extension Editor {
  /// Lets a variable decide a number of an effect: the field shows its name, and its button, "=" and Shift with a click open the list. `send` gets nil to let go.
  func wire(_ f: Field, _ q: EffectNumber, _ e: Effect, at n: Node?, _ send: @escaping (GUID?) -> Void) {
    guard e.canFollow(q) || e.link(q) != nil, texting == nil, let g = engine, let n else { return }; f.codes = [q.code]; guard g.sync({ g.scene.modes.any }) else { return }
    let now = e.link(q), about = now.flatMap { id in g.sync { g.scene.modes.about(id, at: n) } }
    f.variable = FieldVariable(name: now.map { _ in about?.name ?? "Missing variable" }, about: about, choose: { [weak self] v in guard let self else { return }; VariablePicker.show(self, colors: false, at: n, now: now, from: v, use: Bound.use([q.code])) { send($0) } }, drop: { send(nil) }) }
}
