import Foundation

/// Expressions as a person types and reads them: `count + 1`, `"Hello " + name`, `(price > 10 and sale) or free`.
/// https://help.figma.com/hc/en-us/articles/15253194385943
public enum Phrase {
  /// What is wrong, and where in the text it begins.
  public struct Fault: Error, Equatable { public let at: Int, message: String }
  public struct Name { public let id: GUID, name: String, kind: Modes.Kind; public init(_ g: GUID, _ n: String, _ k: Modes.Kind) { id = g; name = n; kind = k } }

  // MARK: Reading
  private static let rank: [[(sign: String, name: String)]] = [[("or", "OR")], [("and", "AND")], [("==", "EQUALS"), ("!=", "NOT_EQUAL"), (">=", "GREATER_THAN_OR_EQUAL"), ("<=", "LESS_THAN_OR_EQUAL"), (">", "GREATER_THAN"), ("<", "LESS_THAN")], [("+", "ADDITION"), ("-", "SUBTRACTION")], [("*", "MULTIPLY"), ("/", "DIVIDE")]]
  /// `names`: the variables that can be used. `kind`: what has to come out.
  public static func read(_ s: String, _ names: [Name], _ kind: Modes.Kind) throws -> Modes.Value {
    let l = Array(s); var at = 0; let known = names.sorted { $0.name.count > $1.name.count }
    func fault(_ m: String, _ k: Int? = nil) -> Fault { Fault(at: min(k ?? at, l.count), message: m) }
    func skip() { while at < l.count, l[at].isWhitespace { at += 1 } }
    func letter(_ k: Int) -> Bool { k < l.count && (l[k].isLetter || l[k].isNumber || l[k] == "_") }
    /// Words such as "and" need an end, signs don't.
    func has(_ w: String) -> Bool { let c = Array(w); guard at + c.count <= l.count, Array(l[at..<at + c.count]) == c else { return false }; return !(c[0].isLetter && letter(at + c.count)) }
    func next(_ w: String) -> Bool { skip(); guard has(w) else { return false }; at += w.count; return true }
    func level(_ k: Int, _ deep: Int) throws -> (Modes.Value, Modes.Kind) {
      guard k < rank.count else { return try one(deep) }; var a = try level(k + 1, deep)
      while true { skip(); let from = at; guard let op = rank[k].first(where: { has($0.sign) }) else { return a }; at += op.sign.count; let b = try level(k + 1, deep); a = try joined(op.name, a, b, op.sign, from) } }
    func joined(_ op: String, _ a: (Modes.Value, Modes.Kind), _ b: (Modes.Value, Modes.Kind), _ sign: String, _ from: Int) throws -> (Modes.Value, Modes.Kind) {
      let out: Modes.Kind; switch op {
      case "ADDITION": if a.1 == .number, b.1 == .number { out = .number } else if [a.1, b.1].allSatisfy({ [.number, .text].contains($0) }) { out = .text } else { throw fault("+ needs numbers or text", from) }
      case "SUBTRACTION", "MULTIPLY", "DIVIDE": guard a.1 == .number, b.1 == .number else { throw fault("\(sign) needs numbers", from) }; out = .number
      case "AND", "OR": guard a.1 == .bool, b.1 == .bool else { throw fault("“\(sign)” needs something true or false on both sides", from) }; out = .bool
      case "EQUALS", "NOT_EQUAL": guard a.1 == b.1 else { throw fault("Both sides of \(sign) have to be of the same kind", from) }; out = .bool
      default: guard a.1 == .number, b.1 == .number else { throw fault("\(sign) needs numbers", from) }; out = .bool }
      return (.formula(.of(op, [a.0, b.0])), out) }
    func one(_ deep: Int) throws -> (Modes.Value, Modes.Kind) {
      skip(); let from = at; guard deep < 64 else { throw fault("Too many brackets") }; guard at < l.count else { throw fault("Something is missing here") }
      if next("(") { let v = try level(0, deep + 1); guard next(")") else { throw fault("A bracket isn't closed", from) }; return v }
      // A variable comes first: its name may be a word or have a sign in it. The longest one counts, and the one with the same capitals.
      func same(_ n: Name, _ loose: Bool) -> Bool { let c = Array(n.name); guard !c.isEmpty, at + c.count <= l.count, !(c.last!.isLetter || c.last!.isNumber) || !letter(at + c.count) else { return false }; let x = String(l[at..<at + c.count]); return loose ? x.lowercased() == n.name.lowercased() : x == n.name }
      if let n = known.first(where: { same($0, false) }) ?? known.first(where: { same($0, true) }), !["true", "false", "not"].contains(n.name) { at += n.name.count; if at < l.count, l[at] == ":" { throw fault("A certain mode of a variable can't be used yet") }; return (.link(n.id), n.kind) }
      if next("!") || next("not") { let v = try one(deep + 1); guard v.1 == .bool else { throw fault("“not” needs something true or false", from) }; return (.formula(.of("NOT", [v.0])), .bool) }
      if next("-") { let v = try one(deep + 1); guard v.1 == .number else { throw fault("- needs a number", from) }; if case .number(let d) = v.0 { return (.number(-d), .number) }; return (.formula(.of("NEGATE", [v.0])), .number) }
      if next("true") { return (.bool(true), .bool) }; if next("false") { return (.bool(false), .bool) }
      if let q = ["\"": "\"", "“": "”"][l[at]] as Character? { at += 1; var t = ""; while at < l.count, l[at] != q, !(q == "”" && l[at] == "\"") { if l[at] == "\\", at + 1 < l.count, l[at + 1] == q || l[at + 1] == "\\" { at += 1 }; t.append(l[at]); at += 1 }; guard at < l.count else { throw fault("The quotation mark isn't closed", from) }; at += 1; return (.text(t), .text) }
      if l[at].isASCII && l[at].isNumber || l[at] == "." { var t = ""; while at < l.count, l[at].isASCII && l[at].isNumber || l[at] == "." { t.append(l[at]); at += 1 }; guard let d = Double(t), d.isFinite, !letter(at) else { at = from; throw fault("That is not a number") }; return (.number(d), .number) }
      while letter(at) { at += 1 }; let w = String(l[from..<at]); at = from; throw fault(w.isEmpty ? "This can't stand here" : "There is no variable “\(w)”. Text needs quotation marks") }
    let v = try level(0, 0); skip(); guard at == l.count else { throw fault("This can't stand here") }
    guard v.1 == kind || kind == .text && v.1 == .number else { throw fault(["This has to be a number", "This has to be text", "This has to be true or false"][kind == .number ? 0 : kind == .text ? 1 : 2], 0) }; return v.0 }

  // MARK: Writing
  /// The same in words. `name` gives the name of a variable.
  public static func text(_ v: Modes.Value, _ name: (GUID) -> String) -> String {
    /// `above`: how tightly what is around it holds on. Between equals the second one needs brackets.
    func say(_ v: Modes.Value, _ above: Int) -> String {
      switch v { case .link(let g): return name(g); case .text(let t): return "\"" + t.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""; case .bool(let b): return b ? "true" : "false"; case .number(let d): return Modes.plain(d)
      case .formula(let f):
        if f.name == "NOT", f.args.count == 1 { return "not " + say(f.args[0], 9) }; if f.name == "NEGATE", f.args.count == 1 { return "-" + say(f.args[0], 9) }
        if let k = rank.firstIndex(where: { $0.contains { $0.name == f.name } }), f.args.count > 1, let sign = rank[k].first(where: { $0.name == f.name })?.sign { let t = f.args.enumerated().map { i, a in say(a, i == 0 ? k : k + 1) }.joined(separator: " \(sign) "); return k < above ? "(" + t + ")" : t }
        return f.text { say($0, 0) }
      default: return Modes.say(v, name) } }
    return say(v, 0) }
}
