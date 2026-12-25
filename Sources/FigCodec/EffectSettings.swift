import Foundation
import CoreGraphics

/// Settings of texture, noise, glass and blurs that grow. Each is written into the field the format keeps it in.
public enum EffectSetting {
  /// How wide and how high the grains are. nil leaves that side as it is.
  case grain(x: CGFloat?, y: CGFloat?)
  case density(CGFloat), strength(CGFloat), noise(Int), second([CGFloat]), clip(Bool), again
  case progressive(Bool), from(CGPoint), to(CGPoint), line(CGPoint, CGPoint), start(CGFloat)
  case depth(CGFloat), bend(CGFloat), parting(CGFloat), angle(CGFloat), light(CGFloat) }

extension Scene {
  private func color(_ c: [CGFloat]) -> Data { encoded(c[0], c[1], c[2], c.count > 3 ? c[3] : 1) }
  private func seeded() -> Data { encoded(Int.random(in: 1...0x3FFF_FFFF)) }
  /// What a new texture, noise or glass has besides the fields every effect has. The numbers are those real files start with.
  static func fresh(_ type: Int) -> Effect? {
    var e = Effect(); e.type = type; let x = EffectExtra(); x.seed = UInt64.random(in: 1...0x3FFF_FFFF); e.extra = x; x.grain = CGPoint(x: 0.5, y: 0.5); x.density = 1
    switch type {
    case 6: e.radius = 8; x.grain = CGPoint(x: 1, y: 1)
    case 7: e.radius = 8; e.color = [0, 0, 0, 0.25]; x.grain = CGPoint(x: 1, y: 1); x.second = [1, 1, 1, 0.25]; x.opacity = 0.25
    case 8: e.radius = 4; x.depth = 20; x.bend = 0.8; x.parting = 0.5; x.angle = -45; x.light = 0.8; x.opacity = 0.15
    default: return nil }
    return e }
  func settings(_ e: Effect) -> [String: Data?] {
    guard let x = e.extra else { return [:] }; var ch: [String: Data?] = [:]
    if e.type == 2 || e.type == 3, x.progressive { ch = ["blurOpType": encoded(1), "startOffset": encoded(x.from.x, x.from.y), "endOffset": encoded(x.to.x, x.to.y), "startRadius": encoded(x.startRadius)] }
    if (6...8).contains(e.type) { ch = ["noiseSize": encoded(x.grain.x, x.grain.y), "seed": encoded(Int(x.seed)), "clipToShape": Data([x.clip ? 1 : 0]), "noiseType": encoded(x.noise), "density": encoded(x.density), "opacity": encoded(x.opacity), "secondaryColor": color(x.second)] }
    if e.type == 6 { for k in ["noiseType", "density", "opacity", "secondaryColor"] { ch[k] = nil } }; if e.type == 7 { ch["clipToShape"] = nil }
    if e.type == 8 { ch.merge(["refractionRadius": encoded(x.depth), "refractionIntensity": encoded(x.bend), "chromaticAberration": encoded(x.parting), "specularAngle": encoded(x.angle), "specularIntensity": encoded(x.light), "bevelSize": encoded(1 as CGFloat), "reflectionDistance": encoded(0 as CGFloat)]) { $1 } }
    return ch }
  func fields(_ s: EffectSetting, _ e: Effect) -> [String: Data?] {
    func part(_ v: CGFloat) -> Data { encoded(min(max(v, 0), 1)) }
    switch s {
    case .grain(let x, let y): func side(_ v: CGFloat) -> CGFloat { min(max(v, 0.1), 100) }; let was = e.extra?.grain ?? CGPoint(x: 1, y: 1)
      var ch: [String: Data?] = ["noiseSize": encoded(x.map(side) ?? was.x, y.map(side) ?? was.y)]; if x != nil { ch["noiseSizeXVar"] = .some(nil) }; if y != nil { ch["noiseSizeYVar"] = .some(nil) }; return ch
    case .density(let v): return ["density": part(v), "densityVar": nil]
    case .strength(let v): return ["opacity": part(v), "effectOpacityVar": nil]
    case .noise(let v): return ["noiseType": encoded(v), "secondaryColor": v == 2 ? color(e.extra?.second ?? [1, 1, 1, 0.25]) : nil].filter { v == 2 || $0.key != "secondaryColor" }
    case .second(let c): return ["secondaryColor": color(c.count > 3 ? c : c + [e.extra?.second.last ?? 1]), "secondaryAuthoredColor": nil, "secondaryColorVar": nil]
    case .clip(let on): return ["clipToShape": Data([on ? 1 : 0])]
    case .again: return ["seed": seeded()]
    case .progressive(let on): guard on else { return ["blurOpType": encoded(0), "startRadiusVar": nil] }; let x = e.extra?.progressive == true ? e.extra : nil
      return ["blurOpType": encoded(1), "startOffset": encoded(x?.from.x ?? 0.5, x?.from.y ?? 0), "endOffset": encoded(x?.to.x ?? 0.5, x?.to.y ?? 1), "startRadius": encoded(x?.startRadius ?? 0)]
    case .line(let a, let b): return ["startOffset": encoded(a.x, a.y), "endOffset": encoded(b.x, b.y)]
    case .from(let p): return ["startOffset": encoded(p.x, p.y)]
    case .to(let p): return ["endOffset": encoded(p.x, p.y)]
    case .start(let v): return ["startRadius": encoded(max(v, 0)), "startRadiusVar": nil]
    case .depth(let v): return ["refractionRadius": encoded(max(v, 0)), "refractionRadiusVar": nil]
    case .bend(let v): return ["refractionIntensity": part(v), "refractionIntensityVar": nil]
    case .parting(let v): return ["chromaticAberration": part(v), "chromaticAberrationVar": nil]
    case .angle(let v): return ["specularAngle": encoded(min(max(v, -180), 180)), "specularAngleVar": nil]
    case .light(let v): return ["specularIntensity": part(v), "specularIntensityVar": nil] } }
}
